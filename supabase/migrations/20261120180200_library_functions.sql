-- EDOX Library: library functions called by the app (RPCs). Each one checks permissions itself.

-- -------------------------------------------------------------------- Plan pricing
create or replace function public.plan_price(p public.subscription_plans, months int, seats int) returns numeric
language plpgsql stable set search_path = '' as $$
declare
  k text := months::text;
  n int := greatest(coalesce(seats, 0), 1);
  slab jsonb;
  base numeric;
begin
  if p.pricing_type in ('fixed', 'base_plus_seat') and p.max_seats is not null and n > p.max_seats then
    return null;
  end if;
  if p.pricing_type = 'fixed' then
    return (p.prices ->> k)::numeric;
  end if;
  if p.pricing_type = 'base_plus_seat' then
    base := (p.prices ->> k)::numeric;
    if base is null then return null; end if;
    return base + greatest(n - coalesce(p.included_seats, 0), 0) * coalesce((p.extra_seat_prices ->> k)::numeric, 0);
  end if;
  for slab in select value from jsonb_array_elements(p.slabs) loop
    if n between (slab ->> 'min_seats')::int and (slab ->> 'max_seats')::int then
      return (slab -> 'prices' ->> k)::numeric;
    end if;
  end loop;
  return null;
end $$;

create or replace function public.plan_seat_limit(p public.subscription_plans, seats int) returns int
language plpgsql stable set search_path = '' as $$
declare
  n int := greatest(coalesce(seats, 0), 1);
  slab jsonb;
begin
  if p.pricing_type <> 'slab' then return p.max_seats; end if;
  for slab in select value from jsonb_array_elements(p.slabs) loop
    if n between (slab ->> 'min_seats')::int and (slab ->> 'max_seats')::int then
      return (slab ->> 'max_seats')::int;
    end if;
  end loop;
  return null;
end $$;

-- Active plans priced for this library's seat count (or a wanted seat count when upgrading).
create or replace function public.quote_plans(lib uuid, wanted_seats int default null)
returns table (plan_id uuid, name text, description text, pricing_type text, months int, price numeric, seat_limit int)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  n int;
begin
  if not (public.is_library_owner(lib) or public.is_platform_admin()) then
    raise exception 'Only the library owner can see the plans.';
  end if;
  n := greatest(coalesce(wanted_seats, 0),
                (select count(*) from public.seats s where s.library_id = lib and s.deleted_at is null)::int);
  return query
    select p.id, p.name, p.description, p.pricing_type, d.m, public.plan_price(p, d.m, n), public.plan_seat_limit(p, n)
    from public.subscription_plans p cross join (values (1), (3), (6), (12)) as d (m)
    where p.is_active and public.plan_price(p, d.m, n) is not null
    order by p.sort_order, p.name, d.m;
end $$;

-- -------------------------------------------------------------------- Libraries
create or replace function public.create_library(
  p_name text, p_address text, p_location text default null, p_owner_name text default null,
  p_latitude double precision default null, p_longitude double precision default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  lib uuid;
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  if nullif(trim(p_owner_name), '') is not null then
    update public.profiles set full_name = trim(p_owner_name) where id = auth.uid();
  end if;
  insert into public.libraries (owner_id, name, address, location, latitude, longitude)
  values (auth.uid(), trim(p_name), trim(p_address), nullif(trim(p_location), ''), p_latitude, p_longitude)
  returning id into lib;
  return lib;
end $$;

-- Libraries the signed-in user owns or works at, with their role and permissions.
create or replace function public.my_libraries()
returns table (
  id uuid, name text, address text, location text, is_trial boolean, access_until timestamptz, seat_limit int,
  plan_name text, reminder_days_before int, role text, permissions jsonb, created_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select l.id, l.name, l.address, l.location, l.is_trial, l.access_until, l.seat_limit, sp.name,
         l.reminder_days_before, 'owner', jsonb_build_object(
           'add_members', true, 'edit_members', true, 'collect_fees', true, 'edit_fees', true,
           'assign_seats', true, 'send_announcements', true, 'manage_expenses', true, 'view_insights', true),
         l.created_at
  from public.libraries l left join public.subscription_plans sp on sp.id = l.plan_id
  where l.owner_id = auth.uid()
  union all
  select l.id, l.name, l.address, l.location, l.is_trial, l.access_until, l.seat_limit, sp.name,
         l.reminder_days_before, 'staff', jsonb_build_object(
           'add_members', s.can_add_members, 'edit_members', s.can_edit_members,
           'collect_fees', s.can_collect_fees, 'edit_fees', s.can_edit_fees,
           'assign_seats', s.can_assign_seats, 'send_announcements', s.can_send_announcements,
           'manage_expenses', s.can_manage_expenses, 'view_insights', s.can_view_insights),
         l.created_at
  from public.library_staff s
  join public.libraries l on l.id = s.library_id
  left join public.subscription_plans sp on sp.id = l.plan_id
  where s.phone = public.current_phone() and l.owner_id <> auth.uid()
  order by created_at $$;

-- -------------------------------------------------------------------- Members
create or replace function public.add_member(
  p_library uuid, p_full_name text, p_mobile text, p_gender text, p_slot uuid, p_months int, p_method text,
  p_alt_mobile text default null, p_email text default null, p_address text default null,
  p_aadhaar text default null, p_plan_label text default null, p_fee numeric default null,
  p_start date default null, p_end date default null, p_seat uuid default null, p_locker uuid default null,
  p_notes text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  slot public.slots;
  default_fee numeric;
  fee numeric;
  start_d date;
  default_end date;
  end_d date;
  new_id uuid;
  seat_text text;
begin
  if not public.can_write_library(p_library, 'add_members') then
    raise exception 'You do not have permission to add members.';
  end if;
  if p_seat is not null and not public.has_library_permission(p_library, 'assign_seats') then
    raise exception 'You do not have permission to assign seats.';
  end if;
  if p_months is null or p_months not between 1 and 24 then raise exception 'Choose a plan of 1 to 24 months.'; end if;
  select * into slot from public.slots where id = p_slot and library_id = p_library;
  if slot.id is null then raise exception 'Choose a slot.'; end if;

  default_fee := slot.default_fee * p_months;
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

  insert into public.members (library_id, full_name, mobile, gender, alt_mobile, email, address, aadhaar, slot_id,
    seat_id, locker_id, plan_label, plan_start, plan_end, notes, created_by)
  values (p_library, trim(p_full_name), p_mobile, p_gender, nullif(p_alt_mobile, ''), nullif(trim(p_email), ''),
    nullif(trim(p_address), ''), nullif(p_aadhaar, ''), p_slot, p_seat, p_locker, p_plan_label, start_d, end_d,
    nullif(trim(p_notes), ''), auth.uid())
  returning id into new_id;

  select label into seat_text from public.seats where id = p_seat;
  insert into public.payments (library_id, member_id, kind, amount, method, months, plan_label, period_start,
    period_end, slot_name, seat_label, collected_by, collected_by_name)
  values (p_library, new_id, 'new', fee, p_method, p_months, p_plan_label, start_d, end_d, slot.name, seat_text,
    auth.uid(), public.actor_name());

  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name) values
    (p_library, new_id, 'joined', jsonb_build_object('slot', slot.name, 'seat', seat_text), auth.uid(), public.actor_name()),
    (p_library, new_id, 'payment', jsonb_build_object('amount', fee, 'method', p_method, 'months', p_months,
      'from', start_d, 'to', end_d), auth.uid(), public.actor_name());
  return new_id;
end $$;

create or replace function public.renew_member(
  p_member uuid, p_months int, p_method text, p_fee numeric default null, p_start date default null,
  p_end date default null, p_plan_label text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  m public.members;
  slot public.slots;
  default_fee numeric;
  fee numeric;
  default_start date;
  start_d date;
  default_end date;
  end_d date;
begin
  select * into m from public.members where id = p_member and deleted_at is null for update;
  if m.id is null then raise exception 'Member not found.'; end if;
  if not public.can_write_library(m.library_id, 'collect_fees') then
    raise exception 'You do not have permission to collect fees.';
  end if;
  if p_months is null or p_months not between 1 and 24 then raise exception 'Choose a plan of 1 to 24 months.'; end if;
  select * into slot from public.slots where id = m.slot_id;
  if slot.id is null then raise exception 'Choose a slot for this member first.'; end if;

  default_fee := slot.default_fee * p_months;
  fee := coalesce(p_fee, default_fee);
  if fee < 0 then raise exception 'The fee cannot be negative.'; end if;
  if fee <> default_fee and not public.has_library_permission(m.library_id, 'edit_fees') then
    raise exception 'You do not have permission to change the fee.';
  end if;

  -- An active plan continues from the day after it ends; an expired one starts today.
  default_start := case when m.plan_end is not null and m.plan_end >= public.today_ist()
                        then m.plan_end + 1 else public.today_ist() end;
  start_d := coalesce(p_start, default_start);
  default_end := (start_d + make_interval(months => p_months) - interval '1 day')::date;
  end_d := coalesce(p_end, default_end);
  if (start_d <> default_start or end_d <> default_end) and not public.is_library_owner(m.library_id) then
    raise exception 'Only the library owner can change plan dates.';
  end if;
  if end_d < start_d then raise exception 'The end date must be after the start date.'; end if;

  update public.members set plan_start = start_d, plan_end = end_d,
    plan_label = coalesce(p_plan_label, plan_label), updated_at = now()
  where id = m.id;

  insert into public.payments (library_id, member_id, kind, amount, method, months, plan_label, period_start,
    period_end, slot_name, seat_label, collected_by, collected_by_name)
  values (m.library_id, m.id, 'renewal', fee, p_method, p_months, coalesce(p_plan_label, m.plan_label), start_d,
    end_d, slot.name, (select label from public.seats where id = m.seat_id), auth.uid(), public.actor_name());

  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (m.library_id, m.id, 'renewal', jsonb_build_object('amount', fee, 'method', p_method, 'months', p_months,
    'from', start_d, 'to', end_d), auth.uid(), public.actor_name());
end $$;

-- Change shift and/or seat without deleting the member. p_seat null = no seat.
create or replace function public.change_member_seat(p_member uuid, p_slot uuid, p_seat uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  m public.members;
begin
  select * into m from public.members where id = p_member and deleted_at is null for update;
  if m.id is null then raise exception 'Member not found.'; end if;
  if not public.can_write_library(m.library_id, 'assign_seats') then
    raise exception 'You do not have permission to assign seats.';
  end if;
  if not exists (select 1 from public.slots where id = p_slot and library_id = m.library_id) then
    raise exception 'Choose a slot.';
  end if;

  update public.members set slot_id = p_slot, seat_id = p_seat, updated_at = now() where id = m.id;

  if m.slot_id is distinct from p_slot then
    insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
    values (m.library_id, m.id, 'slot_changed', jsonb_build_object(
      'from', (select name from public.slots where id = m.slot_id),
      'to', (select name from public.slots where id = p_slot)), auth.uid(), public.actor_name());
  end if;
  if m.seat_id is distinct from p_seat then
    insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
    values (m.library_id, m.id, case when p_seat is null then 'seat_unassigned' else 'seat_changed' end,
      jsonb_build_object('from', (select label from public.seats where id = m.seat_id),
                         'to', (select label from public.seats where id = p_seat)), auth.uid(), public.actor_name());
  end if;
end $$;

-- "These members are expired. Remove them from their seats?"
create or replace function public.unassign_expired_seats(p_library uuid)
returns int language plpgsql security definer set search_path = '' as $$
declare
  m record;
  n int := 0;
begin
  if not public.can_write_library(p_library, 'assign_seats') then
    raise exception 'You do not have permission to assign seats.';
  end if;
  for m in select mm.id, s.label from public.members mm join public.seats s on s.id = mm.seat_id
           where mm.library_id = p_library and mm.deleted_at is null and mm.plan_end < public.today_ist() loop
    update public.members set seat_id = null, updated_at = now() where id = m.id;
    insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
    values (p_library, m.id, 'seat_unassigned', jsonb_build_object('from', m.label, 'reason', 'expired'),
      auth.uid(), public.actor_name());
    n := n + 1;
  end loop;
  return n;
end $$;

-- Bin: deleted members stay recoverable for 1 month.
create or replace function public.delete_member(p_member uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  lib uuid;
begin
  select library_id into lib from public.members where id = p_member and deleted_at is null;
  if lib is null then raise exception 'Member not found.'; end if;
  if not public.can_write_library(lib) then raise exception 'Only the library owner can delete members.'; end if;
  update public.members set deleted_at = now() where id = p_member;
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (lib, p_member, 'deleted', '{}'::jsonb, auth.uid(), public.actor_name());
end $$;

create or replace function public.restore_member(p_member uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  lib uuid;
  kept_seat boolean := true;
begin
  select library_id into lib from public.members
  where id = p_member and deleted_at is not null and deleted_at > now() - interval '1 month';
  if lib is null then raise exception 'This member can no longer be restored.'; end if;
  if not public.can_write_library(lib) then raise exception 'Only the library owner can restore members.'; end if;
  begin
    update public.members set deleted_at = null where id = p_member;
  exception when others then
    -- The seat was given to someone else meanwhile: restore without a seat.
    update public.members set deleted_at = null, seat_id = null where id = p_member;
    kept_seat := false;
  end;
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (lib, p_member, 'restored', jsonb_build_object('kept_seat', kept_seat), auth.uid(), public.actor_name());
  return kept_seat;
end $$;

-- -------------------------------------------------------------------- Seats
-- Add seats by series and range: A, 1..10 -> A1..A10. Existing labels are skipped.
create or replace function public.add_seats(p_library uuid, p_series text, p_from int, p_to int)
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_series text := upper(trim(p_series));
  lim int;
  existing int;
  wanted int;
  added int;
begin
  if not public.can_write_library(p_library) then raise exception 'Only the library owner can add seats.'; end if;
  if v_series !~ '^[A-Z]{1,3}$' then raise exception 'The series must be 1 to 3 letters, like A or AB.'; end if;
  if p_from is null or p_to is null or p_from < 1 or p_to < p_from or p_to - p_from >= 500 then
    raise exception 'Enter a range like 1 to 10 (at most 500 seats at once).';
  end if;
  select seat_limit into lim from public.libraries where id = p_library;
  select count(*) into existing from public.seats where library_id = p_library and deleted_at is null;
  select count(*) into wanted from generate_series(p_from, p_to) g
  where not exists (select 1 from public.seats s where s.library_id = p_library and s.deleted_at is null
                    and s.label = v_series || g::text);
  if lim is not null and existing + wanted > lim then
    raise exception 'SEAT_LIMIT_REACHED: Upgrade your plan. You cannot add more seats.';
  end if;
  insert into public.seats (library_id, series, number)
  select p_library, v_series, g from generate_series(p_from, p_to) g
  where not exists (select 1 from public.seats s where s.library_id = p_library and s.deleted_at is null
                    and s.label = v_series || g::text);
  get diagnostics added = row_count;
  return added;
end $$;

-- Deleting a seat unassigns its members (the app lists them first). Recoverable for 1 month.
create or replace function public.delete_seat(p_seat uuid)
returns int language plpgsql security definer set search_path = '' as $$
declare
  st public.seats;
  m record;
  n int := 0;
begin
  select * into st from public.seats where id = p_seat and deleted_at is null;
  if st.id is null then raise exception 'Seat not found.'; end if;
  if not public.can_write_library(st.library_id) then raise exception 'Only the library owner can delete seats.'; end if;
  for m in select id from public.members where seat_id = p_seat and deleted_at is null loop
    update public.members set seat_id = null, updated_at = now() where id = m.id;
    insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
    values (st.library_id, m.id, 'seat_unassigned', jsonb_build_object('from', st.label, 'reason', 'seat_deleted'),
      auth.uid(), public.actor_name());
    n := n + 1;
  end loop;
  update public.seats set deleted_at = now() where id = p_seat;
  return n;
end $$;

create or replace function public.restore_seat(p_seat uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  st public.seats;
  lim int;
begin
  select * into st from public.seats
  where id = p_seat and deleted_at is not null and deleted_at > now() - interval '1 month';
  if st.id is null then raise exception 'This seat can no longer be restored.'; end if;
  if not public.can_write_library(st.library_id) then raise exception 'Only the library owner can restore seats.'; end if;
  if exists (select 1 from public.seats where library_id = st.library_id and label = st.label and deleted_at is null) then
    raise exception 'Seat % already exists again.', st.label;
  end if;
  select seat_limit into lim from public.libraries where id = st.library_id;
  if lim is not null and (select count(*) from public.seats where library_id = st.library_id and deleted_at is null) >= lim then
    raise exception 'SEAT_LIMIT_REACHED: Upgrade your plan. You cannot add more seats.';
  end if;
  update public.seats set deleted_at = null where id = p_seat;
end $$;

-- -------------------------------------------------------------------- Salaries
-- Pays salary for some months: records an expense and moves "paid up to" forward.
create or replace function public.pay_salary(p_staff uuid, p_months int default 1)
returns date language plpgsql security definer set search_path = '' as $$
declare
  s public.salary_staff;
  new_paid date;
begin
  select * into s from public.salary_staff where id = p_staff for update;
  if s.id is null then raise exception 'Staff record not found.'; end if;
  if not public.can_write_library(s.library_id, 'manage_expenses') then
    raise exception 'You do not have permission to manage expenses.';
  end if;
  if p_months not between 1 and 12 then raise exception 'Pay 1 to 12 months at a time.'; end if;
  new_paid := (coalesce(s.paid_up_to, s.join_date - 1) + make_interval(months => p_months))::date;
  update public.salary_staff set paid_up_to = new_paid where id = s.id;
  if s.monthly_salary > 0 then
    insert into public.expenses (library_id, category, amount, spent_on, notes, created_by)
    values (s.library_id, 'Staff salary', s.monthly_salary * p_months, public.today_ist(),
      format('%s, paid up to %s', s.name, to_char(new_paid, 'DD Mon YYYY')), auth.uid());
  end if;
  return new_paid;
end $$;

-- -------------------------------------------------------------------- Dashboard and insights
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
  select jsonb_build_object(
    'can_see_money', money,
    'monthly_revenue', case when money then (select coalesce(sum(amount), 0) from public.payments
      where library_id = lib and (paid_at at time zone 'Asia/Kolkata')::date >= month_start) end,
    'today_revenue', case when money then (select coalesce(sum(amount), 0) from public.payments
      where library_id = lib and (paid_at at time zone 'Asia/Kolkata')::date = today) end,
    'pending_fees', case when money then (select coalesce(sum(s.default_fee), 0) from public.members m
      join public.slots s on s.id = m.slot_id
      where m.library_id = lib and m.deleted_at is null and m.plan_end < today) end,
    'total_members', (select count(*) from public.members where library_id = lib and deleted_at is null),
    'active_members', (select count(*) from public.members
      where library_id = lib and deleted_at is null and plan_end >= today),
    'total_seats', (select count(*) from public.seats where library_id = lib and deleted_at is null),
    'expired_plans', (select count(*) from public.members
      where library_id = lib and deleted_at is null and plan_end < today),
    'revenue_by_month', case when money then (
      select jsonb_agg(jsonb_build_object('month', to_char(g.m, 'YYYY-MM'), 'amount', coalesce(x.total, 0)) order by g.m)
      from generate_series(date_trunc('month', today::timestamp) - interval '5 months',
                           date_trunc('month', today::timestamp), interval '1 month') as g (m)
      left join (select date_trunc('month', paid_at at time zone 'Asia/Kolkata') as mm, sum(amount) as total
                 from public.payments where library_id = lib group by 1) x on x.mm = g.m) end,
    'expired_with_seat', (
      select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'full_name', m.full_name, 'seat', s.label,
        'plan_end', m.plan_end) order by m.plan_end), '[]'::jsonb)
      from public.members m join public.seats s on s.id = m.seat_id
      where m.library_id = lib and m.deleted_at is null and m.plan_end < today),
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
    'expiries', (select count(*) from public.members where library_id = lib and deleted_at is null and plan_end = d),
    'expiring_members', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'full_name', full_name)), '[]'::jsonb)
      from public.members where library_id = lib and deleted_at is null and plan_end = d),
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
