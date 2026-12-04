-- Seat groups and member delete.
--
-- Seat groups: the seat prefix (series) is now 1 to 5 letters or digits ("A", "Boys", "G2"), matched without
-- case. Each prefix is a group (a card on the Seats screen). Labels: one letter keeps "A12"; longer prefixes use a
-- dash, "Boys-12" (so "B2" + 1 and "B" + 21 can never clash). Seat numbers are unique within a group (database
-- index), adding seats that already exist is refused with the numbers, and a group can be renamed or deleted.
--
-- Members: they can be moved to the Bin (soft delete) by the owner or staff with the new "Delete members"
-- permission. The seats and locker are freed, remembered, and given back on restore if still free. Before this,
-- the app had no delete at all (members were "never deleted"), which is why deleting did not work.

-- ==================================================================== Seats: groups
alter table public.seats drop constraint if exists seats_series_check;
alter table public.seats add constraint seats_series_check check (series ~ '^[A-Za-z0-9]{1,5}$');
alter table public.seats alter column label set expression as (
  case when series ~ '^[A-Za-z]$' then series || number::text else series || '-' || number::text end);
create unique index if not exists seats_group_number_unique on public.seats (library_id, lower(series), number)
  where deleted_at is null;

-- The prefix as stored: trimmed, checked, and spelled like an existing group of the library (case-insensitive);
-- a new one-letter prefix is upper case ("a" -> "A"), longer ones keep their spelling ("Boys").
create or replace function public.seat_group_name(p_library uuid, p_series text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare
  v text := trim(coalesce(p_series, ''));
  existing text;
begin
  if v !~ '^[A-Za-z0-9]{1,5}$' then
    raise exception 'The seat prefix must be 1 to 5 letters or numbers, like A or Boys.';
  end if;
  select series into existing from public.seats
  where library_id = p_library and lower(series) = lower(v) and deleted_at is null limit 1;
  if existing is not null then return existing; end if;
  return case when length(v) = 1 then upper(v) else v end;
end $$;
revoke all on function public.seat_group_name(uuid, text) from public, anon, authenticated;

-- "45–50", "7, 23" for messages.
create or replace function public.number_ranges(p_numbers int[]) returns text
language sql immutable set search_path = '' as $$
  select string_agg(case when lo = hi then lo::text else lo || '–' || hi end, ', ' order by lo)
  from (select min(n) lo, max(n) hi from (select n, n - row_number() over (order by n) grp
        from unnest(p_numbers) n) x group by grp) r $$;

-- Add seats p_from..p_to (one seat: p_from = p_to) to a group (new or existing). Seats that already exist are
-- refused, with their numbers. Returns how many were added.
create or replace function public.add_seats(p_library uuid, p_series text, p_from int, p_to int) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_series text;
  lim int;
  existing int;
  taken int[];
  added int;
begin
  if not public.can_write_library(p_library) then raise exception 'Only the library owner can add seats.'; end if;
  if p_from is null or p_to is null or p_from < 1 or p_to < p_from or p_to > 9999 or p_to - p_from >= 500 then
    raise exception 'Enter a seat number, or a range like 1 to 10 (at most 500 seats at once).';
  end if;
  -- One add at a time per library, so two people cannot add the same seat together.
  perform pg_advisory_xact_lock(hashtext('seats:' || p_library::text));
  v_series := public.seat_group_name(p_library, p_series);
  select array_agg(number order by number) into taken from public.seats
  where library_id = p_library and lower(series) = lower(v_series) and deleted_at is null
    and number between p_from and p_to;
  if taken is not null then
    raise exception 'SEATS_EXIST: % % already exist%.', v_series, public.number_ranges(taken),
      case when cardinality(taken) = 1 then 's' else '' end;
  end if;
  select seat_limit into lim from public.libraries where id = p_library;
  select count(*) into existing from public.seats where library_id = p_library and deleted_at is null;
  if lim is not null and existing + (p_to - p_from + 1) > lim then
    raise exception 'SEAT_LIMIT_REACHED: Upgrade your plan. You cannot add more seats.';
  end if;
  insert into public.seats (library_id, series, number)
  select p_library, v_series, g from generate_series(p_from, p_to) g;
  get diagnostics added = row_count;
  return added;
exception when unique_violation then
  raise exception 'SEATS_EXIST: Some of these seats were just added by someone else. Please check and try again.';
end $$;

-- Rename a group: every seat's label follows (Boys-12 -> Boy-12); members keep their seats.
create or replace function public.rename_seat_group(p_library uuid, p_old text, p_new text) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_new text := trim(coalesce(p_new, ''));
  n int;
begin
  if not public.can_write_library(p_library) then raise exception 'Only the library owner can rename seats.'; end if;
  if v_new !~ '^[A-Za-z0-9]{1,5}$' then
    raise exception 'The seat prefix must be 1 to 5 letters or numbers, like A or Boys.';
  end if;
  if length(v_new) = 1 then v_new := upper(v_new); end if;
  perform pg_advisory_xact_lock(hashtext('seats:' || p_library::text));
  if lower(v_new) <> lower(trim(coalesce(p_old, ''))) and exists (select 1 from public.seats
      where library_id = p_library and lower(series) = lower(v_new) and deleted_at is null) then
    raise exception 'SEAT_GROUP_EXISTS: % already exists. Choose another name.', v_new;
  end if;
  update public.seats set series = v_new
  where library_id = p_library and lower(series) = lower(trim(coalesce(p_old, ''))) and deleted_at is null;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'Seat group not found.'; end if;
  return n;
end $$;
revoke all on function public.rename_seat_group(uuid, text, text) from public, anon;
grant execute on function public.rename_seat_group(uuid, text, text) to authenticated;

-- Delete a group: its seats go to the Bin (restorable for a month, as before); students on them are unassigned.
create or replace function public.delete_seat_group(p_library uuid, p_series text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  s record;
  seats_n int := 0;
  students int := 0;
begin
  if not public.can_write_library(p_library) then raise exception 'Only the library owner can delete seats.'; end if;
  for s in select id from public.seats
           where library_id = p_library and lower(series) = lower(trim(coalesce(p_series, ''))) and deleted_at is null loop
    students := students + public.delete_seat(s.id);
    seats_n := seats_n + 1;
  end loop;
  if seats_n = 0 then raise exception 'Seat group not found.'; end if;
  return jsonb_build_object('seats', seats_n, 'unassigned', students);
end $$;
revoke all on function public.delete_seat_group(uuid, text) from public, anon;
grant execute on function public.delete_seat_group(uuid, text) to authenticated;

-- ==================================================================== Staff permission "Delete members"
alter table public.library_staff add column can_delete_members boolean not null default false;
grant insert (can_delete_members), update (can_delete_members) on public.library_staff to authenticated;

do $$ declare d text := pg_get_functiondef('public.has_library_permission'::regproc); begin
  d := replace(d, $q$when 'mark_attendance' then s.can_mark_attendance$q$,
    $q$when 'mark_attendance' then s.can_mark_attendance
      when 'delete_members' then s.can_delete_members$q$);
  if position('delete_members' in d) = 0 then raise exception 'has_library_permission patch did not apply'; end if;
  execute d;
end $$;

do $$ declare d text := pg_get_functiondef('public.my_libraries'::regproc); begin
  d := replace(d, $q$'mark_attendance', true)$q$, $q$'mark_attendance', true, 'delete_members', true)$q$);
  d := replace(d, $q$'mark_attendance', s.can_mark_attendance)$q$,
    $q$'mark_attendance', s.can_mark_attendance, 'delete_members', s.can_delete_members)$q$);
  if position('can_delete_members' in d) = 0 then raise exception 'my_libraries patch did not apply'; end if;
  execute d;
end $$;

-- ==================================================================== Members: Bin
alter table public.members
  add column deleted_by uuid references public.profiles (id) on delete set null,
  add column deleted_locker_id uuid references public.lockers (id) on delete set null;
alter table public.member_shifts
  add column deleted_seat_id uuid references public.seats (id) on delete set null;

-- Move a member to the Bin: seats and locker are freed (and remembered for a restore). Payments stay.
create or replace function public.delete_member(p_member uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  m public.members;
  seats_n int;
begin
  select * into m from public.members where id = p_member and deleted_at is null for update;
  if m.id is null then raise exception 'Member not found.'; end if;
  if not public.can_write_library(m.library_id, 'delete_members') then
    raise exception 'You do not have permission to delete members.' using errcode = '42501';
  end if;
  update public.member_shifts set deleted_seat_id = seat_id, seat_id = null, updated_at = now()
  where member_id = m.id and seat_id is not null;
  get diagnostics seats_n = row_count;
  update public.members set deleted_at = now(), deleted_by = auth.uid(), deleted_locker_id = locker_id, locker_id = null
  where id = m.id;
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (m.library_id, m.id, 'deleted', jsonb_build_object('seats_freed', seats_n,
    'locker', (select label from public.lockers where id = m.locker_id)), auth.uid(), public.actor_name());
  return jsonb_build_object('seats_freed', seats_n, 'locker_freed', m.locker_id is not null);
end $$;
revoke all on function public.delete_member(uuid) from public, anon;
grant execute on function public.delete_member(uuid) to authenticated;

-- Restore from the Bin within a month: seats and locker come back only if still free.
drop function if exists public.restore_member(uuid);
create function public.restore_member(p_member uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  m public.members;
  r record;
  kept int := 0;
  lost int := 0;
  locker_back boolean := false;
begin
  select * into m from public.members where id = p_member and deleted_at is not null for update;
  if m.id is null then raise exception 'Member not found.'; end if;
  if not public.can_write_library(m.library_id) then raise exception 'Only the library owner can restore members.'; end if;
  if m.personal_data_removed_at is not null or m.deleted_at < now() - interval '1 month' then
    raise exception 'This member can no longer be restored.';
  end if;
  update public.members set deleted_at = null, deleted_by = null where id = m.id;
  for r in select ms.id, ms.deleted_seat_id from public.member_shifts ms
           join public.seats st on st.id = ms.deleted_seat_id
           where ms.member_id = m.id and ms.deleted_seat_id is not null loop
    begin
      if exists (select 1 from public.seats where id = r.deleted_seat_id and deleted_at is null) then
        update public.member_shifts set seat_id = r.deleted_seat_id, updated_at = now() where id = r.id; -- re-checked
        kept := kept + 1;
      else
        lost := lost + 1;
      end if;
    exception when others then
      lost := lost + 1;
    end;
  end loop;
  update public.member_shifts set deleted_seat_id = null where member_id = m.id;
  if m.deleted_locker_id is not null and not exists (select 1 from public.members
      where locker_id = m.deleted_locker_id and deleted_at is null and id <> m.id) then
    update public.members set locker_id = m.deleted_locker_id where id = m.id;
    locker_back := true;
  end if;
  update public.members set deleted_locker_id = null where id = m.id;
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (m.library_id, m.id, 'restored', jsonb_build_object('seats_back', kept, 'seats_taken', lost,
    'locker_back', locker_back), auth.uid(), public.actor_name());
  return jsonb_build_object('seats_back', kept, 'seats_taken', lost, 'locker_back', locker_back,
    'locker_taken', m.deleted_locker_id is not null and not locker_back);
end $$;
revoke all on function public.restore_member(uuid) from public, anon;
grant execute on function public.restore_member(uuid) to authenticated;
