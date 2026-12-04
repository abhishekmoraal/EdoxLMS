-- Libraries and members are never deleted - only updated. A member whose fee is not paid simply expires;
-- a library whose subscription is not paid expires (Reactivate screen). Their shifts and payments stay too.
-- This is enforced in the database, so the app, the daily jobs and the Supabase dashboard cannot delete them.

-- -------------------------------------------------------------------- Refuse deletes
create or replace function public.refuse_delete() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception '% are never deleted. Update them instead (an unpaid member or library simply expires).',
    case tg_table_name
      when 'libraries' then 'Libraries'
      when 'members' then 'Members'
      when 'member_shifts' then 'Member shifts'
      else 'Payments' end;
end $$;

create trigger libraries_never_delete before delete on public.libraries
  for each row execute function public.refuse_delete();
create trigger members_never_delete before delete on public.members
  for each row execute function public.refuse_delete();
create trigger member_shifts_never_delete before delete on public.member_shifts
  for each row execute function public.refuse_delete();
create trigger payments_never_delete before delete on public.payments
  for each row execute function public.refuse_delete();

-- Deleting an owner's login (e.g. in Authentication > Users) no longer deletes their libraries: it is refused.
alter table public.libraries drop constraint libraries_owner_id_fkey,
  add constraint libraries_owner_id_fkey foreign key (owner_id) references public.profiles (id) on delete restrict;

-- -------------------------------------------------------------------- No member delete in the app
drop function public.delete_member(uuid);

-- Any member hidden earlier can still be restored, with no time limit.
create or replace function public.restore_member(p_member uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  lib uuid;
  r record;
  kept_seat boolean := true;
begin
  select library_id into lib from public.members where id = p_member and deleted_at is not null;
  if lib is null then raise exception 'Member not found.'; end if;
  if not public.can_write_library(lib) then raise exception 'Only the library owner can restore members.'; end if;
  update public.members set deleted_at = null where id = p_member;
  for r in select id from public.member_shifts where member_id = p_member and seat_id is not null loop
    begin
      update public.member_shifts set seat_id = seat_id where id = r.id; -- re-checks the seat
    exception when others then
      update public.member_shifts set seat_id = null where id = r.id;
      kept_seat := false;
    end;
  end loop;
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (lib, p_member, 'restored', jsonb_build_object('kept_seat', kept_seat), auth.uid(), public.actor_name());
  return kept_seat;
end $$;

-- -------------------------------------------------------------------- Daily cleanup keeps every member
create or replace function public.purge_old_records()
returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from public.seats where deleted_at is not null and deleted_at < now() - interval '1 month';
  delete from public.notifications where created_at < now() - interval '3 months';
  update public.platform_payments set status = 'cancelled'
  where status = 'created' and created_at < now() - interval '2 days';
end $$;

-- -------------------------------------------------------------------- Shifts end instead of being deleted
-- "Stop this shift": the plan of that shift ends (yesterday, or its start day) and the seat is released.
create or replace function public.remove_member_shift(p_assignment uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  a public.member_shifts;
begin
  select * into a from public.member_shifts where id = p_assignment for update;
  if a.id is null then raise exception 'Shift not found.'; end if;
  if not public.can_write_library(a.library_id, 'assign_seats') then
    raise exception 'You do not have permission to change shifts.';
  end if;
  update public.member_shifts set seat_id = null,
    end_date = least(end_date, greatest(start_date, public.today_ist() - 1)), updated_at = now()
  where id = a.id;
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (a.library_id, a.member_id, 'shift_removed', jsonb_build_object(
    'shift', (select name from public.shifts where id = a.shift_id),
    'seat', (select label from public.seats where id = a.seat_id)), auth.uid(), public.actor_name());
end $$;

-- Adding a shift the member had before reuses (updates) that old record instead of deleting it.
create or replace function public.add_member_shift(p_member uuid, p_shift uuid, p_seat uuid, p_months int,
  p_method text, p_fee numeric default null, p_start date default null, p_end date default null,
  p_plan_label text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  m public.members;
  sh public.shifts;
  old public.member_shifts;
  fee numeric;
  start_d date;
  default_end date;
  end_d date;
  new_id uuid;
begin
  select * into m from public.members where id = p_member and deleted_at is null;
  if m.id is null then raise exception 'Member not found.'; end if;
  if not public.can_write_library(m.library_id, 'collect_fees') then
    raise exception 'You do not have permission to collect fees.';
  end if;
  if p_seat is not null and not public.has_library_permission(m.library_id, 'assign_seats') then
    raise exception 'You do not have permission to assign seats.';
  end if;
  if p_months is null or p_months not between 1 and 24 then raise exception 'Choose a plan of 1 to 24 months.'; end if;
  select * into sh from public.shifts where id = p_shift and library_id = m.library_id and enabled;
  if sh.id is null then raise exception 'Choose a shift that is turned on.'; end if;

  fee := coalesce(p_fee, sh.default_fee * p_months);
  if fee <> sh.default_fee * p_months and not public.has_library_permission(m.library_id, 'edit_fees') then
    raise exception 'You do not have permission to change the fee.';
  end if;
  start_d := coalesce(p_start, public.today_ist());
  default_end := (start_d + make_interval(months => p_months) - interval '1 day')::date;
  end_d := coalesce(p_end, default_end);
  if (start_d <> public.today_ist() or end_d <> default_end) and not public.is_library_owner(m.library_id) then
    raise exception 'Only the library owner can change plan dates.';
  end if;

  select * into old from public.member_shifts where member_id = p_member and shift_id = p_shift for update;
  if old.id is not null then
    if old.end_date >= start_d then
      raise exception '% already has %. Renew it instead.', m.full_name, sh.name;
    end if;
    update public.member_shifts set seat_id = p_seat, start_date = start_d, end_date = end_d,
      plan_label = p_plan_label, updated_at = now()
    where id = old.id returning id into new_id;
  else
    insert into public.member_shifts (library_id, member_id, shift_id, seat_id, start_date, end_date, plan_label)
    values (m.library_id, p_member, p_shift, p_seat, start_d, end_d, p_plan_label)
    returning id into new_id;
  end if;

  perform public.record_shift_payment(m.library_id, p_member, 'new', fee, p_method, p_months, p_plan_label, start_d,
    end_d, array[p_shift], array_remove(array[p_seat], null));
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (m.library_id, p_member, 'shift_added', jsonb_build_object('shift', sh.name, 'amount', fee, 'months', p_months,
    'from', start_d, 'to', end_d, 'seat', (select label from public.seats where id = p_seat)), auth.uid(), public.actor_name());
  return new_id;
end $$;

revoke execute on function public.refuse_delete() from anon, public, authenticated;
