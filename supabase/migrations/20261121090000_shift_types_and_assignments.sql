-- EDOX Library: fixed shift types (max 7 per library) and per-shift seat assignments.
-- Replaces the free-form `slots` and the single slot/seat/plan columns on `members`.
--
-- Rule: two assignments may share a seat only if their shift times do not overlap (computed from the
-- actual timings, on a 24-hour circle) or their date ranges do not overlap. A member's own shifts follow
-- the same rule. Enforced here by triggers, with a row lock on the seat.

-- -------------------------------------------------------------------- Time helpers
-- Overlap of two time ranges on a 24-hour circle. start = end means 24 hours (Complete).
create or replace function public.slots_overlap(a1 time, a2 time, b1 time, b2 time) returns boolean
language plpgsql immutable set search_path = '' as $$
declare
  s1 int := (extract(epoch from a1) / 60)::int;
  e1 int := (extract(epoch from a2) / 60)::int;
  s2 int := (extract(epoch from b1) / 60)::int;
  e2 int := (extract(epoch from b2) / 60)::int;
begin
  if a1 = a2 or b1 = b2 then return true; end if;
  if e1 <= s1 then e1 := e1 + 1440; end if;
  if e2 <= s2 then e2 := e2 + 1440; end if;
  return (s1 < e2 and s2 < e1)
      or (s1 + 1440 < e2 and s2 < e1 + 1440)
      or (s1 < e2 + 1440 and s2 + 1440 < e1);
end $$;

-- Inner range lies fully inside the outer range (both may cross midnight).
create or replace function public.time_within(i1 time, i2 time, o1 time, o2 time) returns boolean
language plpgsql immutable set search_path = '' as $$
declare
  si int := (extract(epoch from i1) / 60)::int;
  ei int := (extract(epoch from i2) / 60)::int;
  so int := (extract(epoch from o1) / 60)::int;
  eo int := (extract(epoch from o2) / 60)::int;
begin
  if o1 = o2 then return true; end if;
  if i1 = i2 then return false; end if;
  if eo <= so then eo := eo + 1440; end if;
  if ei <= si then ei := ei + 1440; end if;
  return (si >= so and ei <= eo) or (si + 1440 >= so and ei + 1440 <= eo);
end $$;

-- "7 AM – 2 PM", or "24 hours".
create or replace function public.time_range_label(a time, b time) returns text
language sql immutable set search_path = '' as $$
  select case when a = b then '24 hours'
    else regexp_replace(to_char(a, 'FMHH12:MI AM'), ':00 ', ' ') || ' – ' ||
         regexp_replace(to_char(b, 'FMHH12:MI AM'), ':00 ', ' ') end $$;

create or replace function public.shift_parent(t text) returns text
language sql immutable set search_path = '' as $$
  select case t when 'morning' then 'day' when 'evening' then 'day'
                when 'night_phase_1' then 'night' when 'night_phase_2' then 'night' end $$;

-- -------------------------------------------------------------------- Shifts
create table public.shifts (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  type text not null check (type in ('complete', 'day', 'morning', 'evening', 'night', 'night_phase_1', 'night_phase_2')),
  name text not null check (length(trim(name)) between 1 and 40),
  start_time time not null,
  end_time time not null,
  default_fee numeric(10, 2) not null default 0 check (default_fee >= 0), -- per month
  enabled boolean not null default false,
  created_at timestamptz not null default now(),
  unique (library_id, type),
  check (type = 'complete' or start_time <> end_time),
  check (type <> 'complete' or (start_time = '00:00' and end_time = '00:00'))
);

create or replace function public.seed_library_shifts(lib uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.shifts (library_id, type, name, start_time, end_time) values
    (lib, 'complete', 'Complete', '00:00', '00:00'),
    (lib, 'day', 'Day', '07:00', '19:00'),
    (lib, 'morning', 'Morning', '07:00', '14:00'),
    (lib, 'evening', 'Evening', '14:00', '19:00'),
    (lib, 'night', 'Night', '19:00', '07:00'),
    (lib, 'night_phase_1', 'Night Phase 1', '19:00', '01:00'),
    (lib, 'night_phase_2', 'Night Phase 2', '01:00', '07:00')
  on conflict (library_id, type) do nothing $$;

create or replace function public.seed_shifts_for_new_library() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform public.seed_library_shifts(new.id);
  return new;
end $$;

create trigger libraries_seed_shifts after insert on public.libraries
  for each row execute function public.seed_shifts_for_new_library();

-- First timing problem among a library's enabled shifts (null = fine). The edited shift's new values
-- are passed in so they can be checked before saving.
create or replace function public.shift_timing_error(lib uuid, p_id uuid default null, p_start time default null,
  p_end time default null, p_enabled boolean default null)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  r record;
begin
  for r in
    with s as (
      select id, type, name,
             case when id = p_id then p_start else start_time end as st,
             case when id = p_id then p_end else end_time end as et,
             case when id = p_id then p_enabled else enabled end as en
      from public.shifts where library_id = lib)
    select 'overlap' as kind, x.name as xn, x.st as xs, x.et as xe, y.name as yn, y.st as ys, y.et as ye
    from s x join s y on (x.type, y.type) in (('morning', 'evening'), ('day', 'night'), ('night_phase_1', 'night_phase_2'))
    where x.en and y.en and public.slots_overlap(x.st, x.et, y.st, y.et)
    union all
    select 'outside', c.name, c.st, c.et, p.name, p.st, p.et
    from s c join s p on p.type = public.shift_parent(c.type)
    where c.en and not public.time_within(c.st, c.et, p.st, p.et)
  loop
    if r.kind = 'overlap' then
      return format('%s (%s) overlaps %s (%s). Please fix the timings.',
        r.xn, public.time_range_label(r.xs, r.xe), r.yn, public.time_range_label(r.ys, r.ye));
    end if;
    return format('%s (%s) must lie inside %s (%s). Please fix the timings.',
      r.xn, public.time_range_label(r.xs, r.xe), r.yn, public.time_range_label(r.ys, r.ye));
  end loop;
  return null;
end $$;

-- -------------------------------------------------------------------- Member shift assignments
create table public.member_shifts (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  member_id uuid not null references public.members (id) on delete cascade,
  shift_id uuid not null references public.shifts (id) on delete restrict,
  seat_id uuid references public.seats (id) on delete set null, -- null = Unassigned
  start_date date not null,
  end_date date not null check (end_date >= start_date),
  plan_label text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (member_id, shift_id)
);
create index member_shifts_seat_idx on public.member_shifts (seat_id) where seat_id is not null;
create index member_shifts_library_end_idx on public.member_shifts (library_id, end_date);

-- Rejects a member's overlapping shifts and a seat already taken in an overlapping shift.
create or replace function public.check_member_shift() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  mem public.members;
  sh public.shifts;
  st public.seats;
  clash record;
begin
  select * into mem from public.members where id = new.member_id for update;
  if mem.id is null or mem.library_id <> new.library_id then raise exception 'Member not found.'; end if;
  if mem.deleted_at is not null then return new; end if; -- members in the bin hold nothing

  select * into sh from public.shifts where id = new.shift_id;
  if sh.id is null or sh.library_id <> new.library_id then raise exception 'Shift not found.'; end if;
  if not sh.enabled and (tg_op = 'INSERT' or old.shift_id is distinct from new.shift_id) then
    raise exception '% is turned off.', sh.name;
  end if;

  -- The member's own shifts must not overlap.
  select os.name into clash from public.member_shifts o join public.shifts os on os.id = o.shift_id
  where o.member_id = new.member_id and o.id <> new.id
    and o.start_date <= new.end_date and new.start_date <= o.end_date
    and public.slots_overlap(os.start_time, os.end_time, sh.start_time, sh.end_time)
  limit 1;
  if found then
    raise exception '% already has %, which overlaps %.', mem.full_name, clash.name, sh.name;
  end if;

  if new.seat_id is null then return new; end if;

  -- Lock the seat so two people cannot take it at the same moment.
  select * into st from public.seats where id = new.seat_id for update;
  if st.id is null or st.library_id <> new.library_id or st.deleted_at is not null then
    raise exception 'This seat does not exist.';
  end if;
  if st.under_maintenance and (tg_op = 'INSERT' or old.seat_id is distinct from new.seat_id) then
    raise exception 'Seat % is under maintenance.', st.label;
  end if;

  select os.name as shift_name, om.full_name as member_name into clash
  from public.member_shifts o
  join public.shifts os on os.id = o.shift_id
  join public.members om on om.id = o.member_id and om.deleted_at is null
  where o.seat_id = new.seat_id and o.id <> new.id
    and o.start_date <= new.end_date and new.start_date <= o.end_date
    and public.slots_overlap(os.start_time, os.end_time, sh.start_time, sh.end_time)
  limit 1;
  if found then
    raise exception 'Seat % is already taken in % by %.', st.label, clash.shift_name, clash.member_name;
  end if;
  new.updated_at := now();
  return new;
end $$;

create trigger member_shifts_check before insert or update of shift_id, seat_id, start_date, end_date
  on public.member_shifts for each row execute function public.check_member_shift();

-- Shift edits: Complete stays 24 hours, the type never changes, timings must be valid, and new
-- timings must not create a clash on any seat or between a member's own shifts.
create or replace function public.check_shift_update() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  err text;
  clash text;
begin
  if new.type <> old.type or new.library_id <> old.library_id then
    raise exception 'The shift type cannot be changed.';
  end if;
  if new.type = 'complete' then
    new.start_time := '00:00';
    new.end_time := '00:00';
  end if;
  err := public.shift_timing_error(new.library_id, new.id, new.start_time, new.end_time, new.enabled);
  if err is not null then raise exception '%', err; end if;

  if (new.start_time, new.end_time) is distinct from (old.start_time, old.end_time) then
    with t as (
      select ms.id, ms.member_id, ms.seat_id, ms.shift_id, ms.start_date, ms.end_date, m.full_name,
             case when ms.shift_id = new.id then new.start_time else sh.start_time end as st,
             case when ms.shift_id = new.id then new.end_time else sh.end_time end as et
      from public.member_shifts ms
      join public.shifts sh on sh.id = ms.shift_id
      join public.members m on m.id = ms.member_id and m.deleted_at is null
      where ms.library_id = new.library_id)
    select string_agg(distinct case when a.member_id = b.member_id
             then format('%s has overlapping shifts', a.full_name)
             else format('Seat %s: %s and %s', se.label, a.full_name, b.full_name) end, '; ')
      into clash
    from t a join t b on a.id < b.id
      and (a.shift_id = new.id or b.shift_id = new.id)
      and (a.seat_id = b.seat_id or a.member_id = b.member_id)
      and a.start_date <= b.end_date and b.start_date <= a.end_date
      and public.slots_overlap(a.st, a.et, b.st, b.et)
    left join public.seats se on se.id = a.seat_id;
    if clash is not null then
      raise exception 'These new timings would create clashes: %. Move these members first.', clash;
    end if;
  end if;
  return new;
end $$;

create trigger shifts_check before update on public.shifts
  for each row execute function public.check_shift_update();

-- -------------------------------------------------------------------- Move existing data
create table if not exists public._shift_migration_notes (note text);
alter table public._shift_migration_notes enable row level security;

do $$
declare
  s record;
  m record;
  mapped_type text;
  target public.shifts;
begin
  perform public.seed_library_shifts(id) from public.libraries;

  create temp table slot_map (slot_id uuid, shift_id uuid) on commit drop;

  for s in select * from public.slots order by created_at loop
    mapped_type := case
      when s.name ~* '(complete|full|24)' then 'complete'
      when s.name ~* '(phase ?1|night ?1)' then 'night_phase_1'
      when s.name ~* '(phase ?2|night ?2)' then 'night_phase_2'
      when s.name ~* 'morning' then 'morning'
      when s.name ~* 'evening' then 'evening'
      when s.name ~* 'night' then 'night'
      when s.name ~* 'day' then 'day'
    end;
    select * into target from public.shifts where library_id = s.library_id and type = mapped_type;
    if mapped_type is null then
      insert into public._shift_migration_notes values (format('Shift "%s" (%s) could not be matched to a shift type.',
        s.name, public.time_range_label(s.start_time, s.end_time)));
      continue;
    end if;
    if exists (select 1 from slot_map sm where sm.shift_id = target.id) then
      insert into public._shift_migration_notes values (format('Shift "%s" maps to %s, which is already taken by another shift.',
        s.name, target.name));
      continue;
    end if;
    begin
      update public.shifts set name = s.name,
        start_time = case when mapped_type = 'complete' then start_time else s.start_time end,
        end_time = case when mapped_type = 'complete' then end_time else s.end_time end,
        default_fee = s.default_fee, enabled = true
      where id = target.id;
      insert into slot_map values (s.id, target.id);
    exception when others then
      insert into public._shift_migration_notes values (format('Shift "%s" (%s) could not be turned on as %s: %s',
        s.name, public.time_range_label(s.start_time, s.end_time), target.name, sqlerrm));
    end;
  end loop;

  for m in
    select mb.*, sm.shift_id as new_shift_id from public.members mb left join slot_map sm on sm.slot_id = mb.slot_id
  loop
    if m.slot_id is null then continue; end if;
    if m.new_shift_id is null then
      insert into public._shift_migration_notes values (format('Member "%s" has no shift now (old shift could not be mapped).', m.full_name));
      continue;
    end if;
    begin
      insert into public.member_shifts (library_id, member_id, shift_id, seat_id, start_date, end_date, plan_label)
      values (m.library_id, m.id, m.new_shift_id, m.seat_id, coalesce(m.plan_start, m.created_at::date),
        greatest(coalesce(m.plan_end, m.plan_start, m.created_at::date), coalesce(m.plan_start, m.created_at::date)),
        m.plan_label);
    exception when others then
      insert into public.member_shifts (library_id, member_id, shift_id, seat_id, start_date, end_date, plan_label)
      values (m.library_id, m.id, m.new_shift_id, null, coalesce(m.plan_start, m.created_at::date),
        greatest(coalesce(m.plan_end, m.plan_start, m.created_at::date), coalesce(m.plan_start, m.created_at::date)),
        m.plan_label);
      insert into public._shift_migration_notes values (format('Member "%s" lost the seat during migration: %s', m.full_name, sqlerrm));
    end;
  end loop;
end $$;

-- -------------------------------------------------------------------- Remove the old model
drop trigger members_check_seat on public.members;
drop function public.check_member_seat();
drop function public.add_member(uuid, text, text, text, uuid, int, text, text, text, text, text, text, numeric, date, date,
  uuid, uuid, text);
drop function public.renew_member(uuid, int, text, numeric, date, date, text);
drop function public.change_member_seat(uuid, uuid, uuid);
alter table public.members drop column slot_id, drop column seat_id, drop column plan_start, drop column plan_end,
  drop column plan_label;
drop table public.slots;
drop function public.check_slot();

-- -------------------------------------------------------------------- Access
alter table public.shifts enable row level security;
alter table public.member_shifts enable row level security;

create policy shifts_select on public.shifts for select to authenticated using (public.can_read_library(library_id));
create policy shifts_update on public.shifts for update to authenticated
  using (public.can_write_library(library_id)) with check (public.can_write_library(library_id));
create policy member_shifts_select on public.member_shifts for select to authenticated
  using (public.can_read_library(library_id));

revoke all on public.shifts, public.member_shifts from anon;
revoke insert, update, delete on public.shifts from authenticated;
grant update (name, start_time, end_time, default_fee) on public.shifts to authenticated;
revoke insert, update, delete on public.member_shifts from authenticated;

-- -------------------------------------------------------------------- Functions
create or replace function public.shift_names(ids uuid[]) returns text
language sql stable security definer set search_path = '' as $$
  select string_agg(name, ' + ' order by start_time) from public.shifts where id = any(ids) $$;

-- Turn a shift on or off. Turning off releases the seats of its members (plan and payments stay).
create or replace function public.set_shift_enabled(p_shift uuid, p_enabled boolean)
returns int language plpgsql security definer set search_path = '' as $$
declare
  sh public.shifts;
  r record;
  n int := 0;
begin
  select * into sh from public.shifts where id = p_shift;
  if sh.id is null then raise exception 'Shift not found.'; end if;
  if not public.can_write_library(sh.library_id) then raise exception 'Only the library owner can change shifts.'; end if;
  if not p_enabled then
    for r in select ms.id, ms.member_id, se.label from public.member_shifts ms join public.seats se on se.id = ms.seat_id
             where ms.shift_id = p_shift loop
      update public.member_shifts set seat_id = null, updated_at = now() where id = r.id;
      insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
      values (sh.library_id, r.member_id, 'seat_unassigned',
        jsonb_build_object('from', r.label, 'shift', sh.name, 'reason', 'shift_turned_off'), auth.uid(), public.actor_name());
      n := n + 1;
    end loop;
  end if;
  update public.shifts set enabled = p_enabled where id = p_shift;
  return n;
end $$;

-- Shared by add_member / add_member_shift: one payment for one or more shifts.
create or replace function public.record_shift_payment(p_library uuid, p_member uuid, p_kind text, p_amount numeric,
  p_method text, p_months int, p_label text, p_start date, p_end date, p_shift_ids uuid[], p_seat_ids uuid[])
returns void language sql security definer set search_path = '' as $$
  insert into public.payments (library_id, member_id, kind, amount, method, months, plan_label, period_start,
    period_end, slot_name, seat_label, collected_by, collected_by_name)
  values (p_library, p_member, p_kind, p_amount, p_method, p_months, p_label, p_start, p_end,
    public.shift_names(p_shift_ids),
    (select string_agg(distinct label, ', ') from public.seats where id = any(p_seat_ids)),
    auth.uid(), public.actor_name()) $$;

-- Add a member with one or more shifts (each with an optional seat) and record the first payment.
-- p_shifts: [{"shift_id": "...", "seat_id": "..." | null}, ...]
create or replace function public.add_member(
  p_library uuid, p_full_name text, p_mobile text, p_gender text, p_shifts jsonb, p_months int, p_method text,
  p_alt_mobile text default null, p_email text default null, p_address text default null,
  p_aadhaar text default null, p_plan_label text default null, p_fee numeric default null,
  p_start date default null, p_end date default null, p_locker uuid default null, p_notes text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  shift_ids uuid[];
  seat_ids uuid[];
  default_fee numeric;
  fee numeric;
  start_d date;
  default_end date;
  end_d date;
  new_id uuid;
  item jsonb;
begin
  if not public.can_write_library(p_library, 'add_members') then
    raise exception 'You do not have permission to add members.';
  end if;
  if p_months is null or p_months not between 1 and 24 then raise exception 'Choose a plan of 1 to 24 months.'; end if;
  select array_agg((x ->> 'shift_id')::uuid), array_agg((x ->> 'seat_id')::uuid) filter (where x ->> 'seat_id' is not null)
    into shift_ids, seat_ids from jsonb_array_elements(coalesce(p_shifts, '[]'::jsonb)) x;
  if coalesce(array_length(shift_ids, 1), 0) = 0 then raise exception 'Choose at least one shift.'; end if;
  if coalesce(array_length(seat_ids, 1), 0) > 0 and not public.has_library_permission(p_library, 'assign_seats') then
    raise exception 'You do not have permission to assign seats.';
  end if;
  if (select count(*) from public.shifts where id = any(shift_ids) and library_id = p_library and enabled)
     <> array_length(shift_ids, 1) then
    raise exception 'Choose shifts that are turned on.';
  end if;

  select sum(s.default_fee) * p_months into default_fee from public.shifts s where s.id = any(shift_ids);
  fee := coalesce(p_fee, default_fee);
  if fee < 0 then raise exception 'The fee cannot be negative.'; end if;
  if fee <> default_fee and not public.has_library_permission(p_library, 'edit_fees') then
    raise exception 'You do not have permission to change the fee.';
  end if;
  start_d := coalesce(p_start, public.today_ist());
  default_end := (start_d + make_interval(months => p_months) - interval '1 day')::date;
  end_d := coalesce(p_end, default_end);
  if (start_d <> public.today_ist() or end_d <> default_end) and not public.is_library_owner(p_library) then
    raise exception 'Only the library owner can change plan dates.';
  end if;
  if end_d < start_d then raise exception 'The end date must be after the start date.'; end if;
  if p_locker is not null and not exists (select 1 from public.lockers where id = p_locker and library_id = p_library) then
    raise exception 'Locker not found.';
  end if;

  insert into public.members (library_id, full_name, mobile, gender, alt_mobile, email, address, aadhaar, locker_id,
    notes, created_by)
  values (p_library, trim(p_full_name), p_mobile, p_gender, nullif(p_alt_mobile, ''), nullif(trim(p_email), ''),
    nullif(trim(p_address), ''), nullif(p_aadhaar, ''), p_locker, nullif(trim(p_notes), ''), auth.uid())
  returning id into new_id;

  for item in select * from jsonb_array_elements(p_shifts) loop
    insert into public.member_shifts (library_id, member_id, shift_id, seat_id, start_date, end_date, plan_label)
    values (p_library, new_id, (item ->> 'shift_id')::uuid, (item ->> 'seat_id')::uuid, start_d, end_d, p_plan_label);
  end loop;

  perform public.record_shift_payment(p_library, new_id, 'new', fee, p_method, p_months, p_plan_label, start_d, end_d,
    shift_ids, seat_ids);
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name) values
    (p_library, new_id, 'joined', jsonb_build_object('slot', public.shift_names(shift_ids),
      'seat', (select string_agg(distinct label, ', ') from public.seats where id = any(seat_ids))),
      auth.uid(), public.actor_name()),
    (p_library, new_id, 'payment', jsonb_build_object('amount', fee, 'method', p_method, 'months', p_months,
      'from', start_d, 'to', end_d), auth.uid(), public.actor_name());
  return new_id;
end $$;

-- Add another shift to an existing member (with its own dates and payment).
create or replace function public.add_member_shift(p_member uuid, p_shift uuid, p_seat uuid, p_months int,
  p_method text, p_fee numeric default null, p_start date default null, p_end date default null,
  p_plan_label text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  m public.members;
  sh public.shifts;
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

  -- An old, expired row for the same shift is replaced.
  delete from public.member_shifts where member_id = p_member and shift_id = p_shift and end_date < public.today_ist();
  insert into public.member_shifts (library_id, member_id, shift_id, seat_id, start_date, end_date, plan_label)
  values (m.library_id, p_member, p_shift, p_seat, start_d, end_d, p_plan_label)
  returning id into new_id;

  perform public.record_shift_payment(m.library_id, p_member, 'new', fee, p_method, p_months, p_plan_label, start_d,
    end_d, array[p_shift], array_remove(array[p_seat], null));
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (m.library_id, p_member, 'shift_added', jsonb_build_object('shift', sh.name, 'amount', fee, 'months', p_months,
    'from', start_d, 'to', end_d, 'seat', (select label from public.seats where id = p_seat)), auth.uid(), public.actor_name());
  return new_id;
end $$;

-- Renew one or more shifts of a member with one payment. Returns the shifts that lost their seat
-- (the seat was given to someone else after expiry).
create or replace function public.renew_member_shifts(p_assignments uuid[], p_months int, p_method text,
  p_fee numeric default null, p_start date default null, p_end date default null, p_plan_label text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  a record;
  lib uuid;
  v_member uuid;
  default_fee numeric;
  fee numeric;
  today date := public.today_ist();
  default_start date;
  start_d date;
  end_d date;
  period_start date;
  period_end date;
  lost jsonb := '[]'::jsonb;
  shift_ids uuid[] := '{}';
  seat_ids uuid[] := '{}';
begin
  if coalesce(array_length(p_assignments, 1), 0) = 0 then raise exception 'Choose at least one shift to renew.'; end if;
  select min(library_id::text)::uuid, min(member_id::text)::uuid
    into lib, v_member from public.member_shifts where id = any(p_assignments);
  if lib is null or (select count(distinct member_id) from public.member_shifts where id = any(p_assignments)) <> 1 then
    raise exception 'Choose shifts of one member.';
  end if;
  if exists (select 1 from public.members where id = v_member and deleted_at is not null) then
    raise exception 'Member not found.';
  end if;
  if not public.can_write_library(lib, 'collect_fees') then raise exception 'You do not have permission to collect fees.'; end if;
  if p_months is null or p_months not between 1 and 24 then raise exception 'Choose a plan of 1 to 24 months.'; end if;

  select sum(s.default_fee) * p_months into default_fee
  from public.member_shifts ms join public.shifts s on s.id = ms.shift_id where ms.id = any(p_assignments);
  fee := coalesce(p_fee, default_fee);
  if fee < 0 then raise exception 'The fee cannot be negative.'; end if;
  if fee <> default_fee and not public.has_library_permission(lib, 'edit_fees') then
    raise exception 'You do not have permission to change the fee.';
  end if;
  if (p_start is not null or p_end is not null) and not public.is_library_owner(lib) then
    raise exception 'Only the library owner can change plan dates.';
  end if;

  for a in select ms.*, s.name as shift_name from public.member_shifts ms join public.shifts s on s.id = ms.shift_id
           where ms.id = any(p_assignments) for update of ms loop
    -- An active plan continues from the day after it ends; an expired one starts today.
    default_start := case when a.end_date >= today then a.end_date + 1 else today end;
    start_d := coalesce(p_start, default_start);
    end_d := coalesce(p_end, (start_d + make_interval(months => p_months) - interval '1 day')::date);
    if end_d < start_d then raise exception 'The end date must be after the start date.'; end if;
    begin
      update public.member_shifts set
        start_date = case when start_d <= a.end_date + 1 then least(a.start_date, start_d) else start_d end,
        end_date = end_d, plan_label = coalesce(p_plan_label, plan_label), updated_at = now()
      where id = a.id;
    exception when others then
      -- The seat is taken for the new dates: renew without a seat.
      update public.member_shifts set seat_id = null,
        start_date = case when start_d <= a.end_date + 1 then least(a.start_date, start_d) else start_d end,
        end_date = end_d, plan_label = coalesce(p_plan_label, plan_label), updated_at = now()
      where id = a.id;
      lost := lost || jsonb_build_array(a.shift_name);
    end;
    shift_ids := shift_ids || a.shift_id;
    if a.seat_id is not null then seat_ids := seat_ids || a.seat_id; end if;
    period_start := least(coalesce(period_start, start_d), start_d);
    period_end := greatest(coalesce(period_end, end_d), end_d);
  end loop;

  perform public.record_shift_payment(lib, v_member, 'renewal', fee, p_method, p_months, p_plan_label, period_start,
    period_end, shift_ids, seat_ids);
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (lib, v_member, 'renewal', jsonb_build_object('amount', fee, 'method', p_method, 'months', p_months,
    'from', period_start, 'to', period_end, 'shift', public.shift_names(shift_ids)), auth.uid(), public.actor_name());
  return lost;
end $$;

-- Change the shift and/or seat of one assignment (dates and payment stay). p_seat null = unassigned.
create or replace function public.change_member_shift(p_assignment uuid, p_shift uuid, p_seat uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  a public.member_shifts;
begin
  select * into a from public.member_shifts where id = p_assignment for update;
  if a.id is null then raise exception 'Shift not found.'; end if;
  if not public.can_write_library(a.library_id, 'assign_seats') then
    raise exception 'You do not have permission to assign seats.';
  end if;
  update public.member_shifts set shift_id = p_shift, seat_id = p_seat, updated_at = now() where id = a.id;
  if a.shift_id is distinct from p_shift then
    insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
    values (a.library_id, a.member_id, 'slot_changed', jsonb_build_object(
      'from', (select name from public.shifts where id = a.shift_id),
      'to', (select name from public.shifts where id = p_shift)), auth.uid(), public.actor_name());
  end if;
  if a.seat_id is distinct from p_seat then
    insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
    values (a.library_id, a.member_id, case when p_seat is null then 'seat_unassigned' else 'seat_changed' end,
      jsonb_build_object('from', (select label from public.seats where id = a.seat_id),
                         'to', (select label from public.seats where id = p_seat),
                         'shift', (select name from public.shifts where id = p_shift)), auth.uid(), public.actor_name());
  end if;
end $$;

-- Stop one shift of a member (the plan of that shift ends now; payments stay).
create or replace function public.remove_member_shift(p_assignment uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  a public.member_shifts;
begin
  select * into a from public.member_shifts where id = p_assignment;
  if a.id is null then raise exception 'Shift not found.'; end if;
  if not public.can_write_library(a.library_id, 'assign_seats') then
    raise exception 'You do not have permission to change shifts.';
  end if;
  delete from public.member_shifts where id = a.id;
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (a.library_id, a.member_id, 'shift_removed', jsonb_build_object(
    'shift', (select name from public.shifts where id = a.shift_id),
    'seat', (select label from public.seats where id = a.seat_id)), auth.uid(), public.actor_name());
end $$;

-- "These members are expired. Remove them from their seats?" (per shift)
create or replace function public.unassign_expired_seats(p_library uuid)
returns int language plpgsql security definer set search_path = '' as $$
declare
  r record;
  n int := 0;
begin
  if not public.can_write_library(p_library, 'assign_seats') then
    raise exception 'You do not have permission to assign seats.';
  end if;
  for r in select ms.id, ms.member_id, se.label, sh.name as shift_name
           from public.member_shifts ms
           join public.seats se on se.id = ms.seat_id
           join public.shifts sh on sh.id = ms.shift_id
           join public.members m on m.id = ms.member_id and m.deleted_at is null
           where ms.library_id = p_library and ms.end_date < public.today_ist() loop
    update public.member_shifts set seat_id = null, updated_at = now() where id = r.id;
    insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
    values (p_library, r.member_id, 'seat_unassigned', jsonb_build_object('from', r.label, 'shift', r.shift_name,
      'reason', 'expired'), auth.uid(), public.actor_name());
    n := n + 1;
  end loop;
  return n;
end $$;

-- Restoring from the Bin keeps each seat only if it is still free.
create or replace function public.restore_member(p_member uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  lib uuid;
  r record;
  kept_seat boolean := true;
begin
  select library_id into lib from public.members
  where id = p_member and deleted_at is not null and deleted_at > now() - interval '1 month';
  if lib is null then raise exception 'This member can no longer be restored.'; end if;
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

-- Deleting a seat unassigns its members (the app lists them first). Recoverable for 1 month.
create or replace function public.delete_seat(p_seat uuid)
returns int language plpgsql security definer set search_path = '' as $$
declare
  st public.seats;
  r record;
  n int := 0;
begin
  select * into st from public.seats where id = p_seat and deleted_at is null;
  if st.id is null then raise exception 'Seat not found.'; end if;
  if not public.can_write_library(st.library_id) then raise exception 'Only the library owner can delete seats.'; end if;
  for r in select ms.id, ms.member_id, sh.name as shift_name from public.member_shifts ms
           join public.shifts sh on sh.id = ms.shift_id where ms.seat_id = p_seat loop
    update public.member_shifts set seat_id = null, updated_at = now() where id = r.id;
    insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
    values (st.library_id, r.member_id, 'seat_unassigned', jsonb_build_object('from', st.label, 'shift', r.shift_name,
      'reason', 'seat_deleted'), auth.uid(), public.actor_name());
    n := n + 1;
  end loop;
  update public.seats set deleted_at = now() where id = p_seat;
  return n;
end $$;

create or replace function public.library_dashboard(lib uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  today date := public.today_ist();
  month_start date := date_trunc('month', today::timestamp)::date;
  money boolean;
  result jsonb;
begin
  if not public.can_read_library(lib) then raise exception 'No access to this library.'; end if;
  money := public.has_library_permission(lib, 'view_insights') or public.has_library_permission(lib, 'collect_fees')
           or public.is_platform_admin();
  with live as (
    select ms.*, s.name as shift_name, s.default_fee, m.full_name
    from public.member_shifts ms
    join public.members m on m.id = ms.member_id and m.deleted_at is null
    join public.shifts s on s.id = ms.shift_id
    where ms.library_id = lib)
  select jsonb_build_object(
    'can_see_money', money,
    'monthly_revenue', case when money then (select coalesce(sum(amount), 0) from public.payments
      where library_id = lib and (paid_at at time zone 'Asia/Kolkata')::date >= month_start) end,
    'today_revenue', case when money then (select coalesce(sum(amount), 0) from public.payments
      where library_id = lib and (paid_at at time zone 'Asia/Kolkata')::date = today) end,
    'pending_fees', case when money then (select coalesce(sum(default_fee), 0) from live where end_date < today) end,
    'total_members', (select count(*) from public.members where library_id = lib and deleted_at is null),
    'active_members', (select count(distinct member_id) from live where end_date >= today),
    'total_seats', (select count(*) from public.seats where library_id = lib and deleted_at is null),
    'expired_plans', (select count(*) from live where end_date < today),
    'revenue_by_month', case when money then (
      select jsonb_agg(jsonb_build_object('month', to_char(g.m, 'YYYY-MM'), 'amount', coalesce(x.total, 0)) order by g.m)
      from generate_series(date_trunc('month', today::timestamp) - interval '5 months',
                           date_trunc('month', today::timestamp), interval '1 month') as g (m)
      left join (select date_trunc('month', paid_at at time zone 'Asia/Kolkata') as mm, sum(amount) as total
                 from public.payments where library_id = lib group by 1) x on x.mm = g.m) end,
    'expired_with_seat', (
      select coalesce(jsonb_agg(jsonb_build_object('id', l.member_id, 'full_name', l.full_name,
        'seat', se.label || ' (' || l.shift_name || ')', 'plan_end', l.end_date) order by l.end_date), '[]'::jsonb)
      from live l join public.seats se on se.id = l.seat_id where l.end_date < today),
    'recent_activities', (
      select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at desc), '[]'::jsonb)
      from (select ev.kind, ev.details, ev.actor_name, ev.created_at, mm.full_name as member_name, mm.id as member_id
            from public.member_events ev join public.members mm on mm.id = ev.member_id
            where ev.library_id = lib order by ev.created_at desc limit 10) e)
  ) into result;
  return result;
end $$;

create or replace function public.library_insights(lib uuid, p_day date default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  d date := coalesce(p_day, public.today_ist());
  result jsonb;
begin
  if not (public.has_library_permission(lib, 'view_insights') or public.is_platform_admin()) then
    raise exception 'You do not have permission to see insights.';
  end if;
  select jsonb_build_object(
    'day', d,
    'members_joined', (select count(*) from public.payments
      where library_id = lib and kind = 'new' and (paid_at at time zone 'Asia/Kolkata')::date = d),
    'fees_collected', (select coalesce(sum(amount), 0) from public.payments
      where library_id = lib and (paid_at at time zone 'Asia/Kolkata')::date = d),
    'renewals', (select count(*) from public.payments
      where library_id = lib and kind = 'renewal' and (paid_at at time zone 'Asia/Kolkata')::date = d),
    'expiries', (select count(*) from public.member_shifts ms join public.members m on m.id = ms.member_id
      where ms.library_id = lib and m.deleted_at is null and ms.end_date = d),
    'expiring_members', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id,
        'full_name', m.full_name || ' (' || s.name || ')')), '[]'::jsonb)
      from public.member_shifts ms join public.members m on m.id = ms.member_id join public.shifts s on s.id = ms.shift_id
      where ms.library_id = lib and m.deleted_at is null and ms.end_date = d),
    'income_vs_expenses', (
      select jsonb_agg(jsonb_build_object('month', to_char(g.m, 'YYYY-MM'),
        'income', coalesce((select sum(amount) from public.payments where library_id = lib
          and date_trunc('month', paid_at at time zone 'Asia/Kolkata') = g.m), 0),
        'expenses', coalesce((select sum(amount) from public.expenses where library_id = lib
          and date_trunc('month', spent_on::timestamp) = g.m), 0)) order by g.m)
      from generate_series(date_trunc('month', d::timestamp) - interval '5 months',
                           date_trunc('month', d::timestamp), interval '1 month') as g (m))
  ) into result;
  return result;
end $$;

-- Daily cleanup: Bin after 1 month; personal data of members whose every shift ended more than a month ago.
create or replace function public.purge_old_records()
returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from public.members where deleted_at is not null and deleted_at < now() - interval '1 month';
  delete from public.members m where m.deleted_at is null
    and coalesce((select max(end_date) from public.member_shifts where member_id = m.id), m.created_at::date)
        < public.today_ist() - interval '1 month';
  delete from public.seats where deleted_at is not null and deleted_at < now() - interval '1 month';
  delete from public.notifications where created_at < now() - interval '3 months';
  update public.platform_payments set status = 'cancelled'
  where status = 'created' and created_at < now() - interval '2 days';
end $$;

-- -------------------------------------------------------------------- Function privileges
revoke execute on all functions in schema public from anon, public;
grant execute on all functions in schema public to authenticated;
revoke execute on function public.apply_platform_payment(uuid, text) from authenticated;
revoke execute on function public.send_daily_summaries() from authenticated;
revoke execute on function public.purge_old_records() from authenticated;
revoke execute on function public.handle_auth_user() from authenticated;
revoke execute on function public.log_member_edit() from authenticated;
revoke execute on function public.check_member_shift() from authenticated;
revoke execute on function public.check_shift_update() from authenticated;
revoke execute on function public.seed_shifts_for_new_library() from authenticated;
revoke execute on function public.seed_library_shifts(uuid) from authenticated;
revoke execute on function public.record_shift_payment(uuid, uuid, text, numeric, text, int, text, date, date, uuid[], uuid[])
  from authenticated;
