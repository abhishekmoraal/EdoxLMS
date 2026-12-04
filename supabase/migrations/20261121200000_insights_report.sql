-- Insights for any period (day, week, month or a custom range, India dates), compared with the period just before
-- it, plus the records behind every number so each one can be opened in the app:
--   payments and expenses of the period, money by method / new vs renewal / shift, seat occupancy today,
--   members (active, expiring in 7 days, expired, joined, renewed, lapsed), and 6-month trends.
-- Same access as before: the "See revenue and insights" permission (owner, staff with it) or Administration.

create or replace function public.library_insights_report(lib uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  today date := public.today_ist();
  days int;
  prev_from date;
  prev_to date;
  result jsonb;
begin
  if not (public.has_library_permission(lib, 'view_insights') or public.is_platform_admin()) then
    raise exception 'You do not have permission to see insights.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'Choose a valid period.'; end if;
  days := p_to - p_from + 1;
  prev_to := p_from - 1;
  prev_from := p_from - days;

  with
  pay as (
    select p.id, p.member_id, coalesce(m.full_name, i.data_snapshot #>> '{member,full_name}') as member_name,
           p.kind, p.method, p.amount, p.paid_at, (p.paid_at at time zone 'Asia/Kolkata')::date as paid_on,
           i.data_snapshot -> 'items' as items
    from public.payments p
    left join public.members m on m.id = p.member_id
    left join public.invoices i on i.payment_id = p.id
    where p.library_id = lib and (p.paid_at at time zone 'Asia/Kolkata')::date between prev_from and p_to),
  cur as (select * from pay where paid_on >= p_from),
  prev as (select * from pay where paid_on <= prev_to),
  ex as (
    select e.id, e.spent_on, e.category, e.amount, e.notes, e.category = 'Staff salary' as is_salary
    from public.expenses e where e.library_id = lib and e.spent_on between prev_from and p_to),
  -- one row per shift paid for (from the invoice lines; older payments: the whole amount under the payment's shift)
  pay_lines as (
    select c.id as payment_id, coalesce(e ->> 'shift_name', 'Shift') as shift_name,
           coalesce((e ->> 'amount')::numeric, 0) as amount
    from cur c cross join lateral jsonb_array_elements(coalesce(c.items, '[]'::jsonb)) e
    union all
    select c.id, coalesce(p.slot_name, 'Shift'), c.amount
    from cur c join public.payments p on p.id = c.id
    where c.items is null or jsonb_array_length(c.items) = 0),
  shifts_on as (
    select s.* from public.shifts s where s.library_id = lib and s.enabled),
  seats_ok as (
    select se.* from public.seats se where se.library_id = lib and se.deleted_at is null and not se.under_maintenance),
  booked_today as (
    select ms.shift_id, ms.seat_id, se.label as seat_label, ms.member_id, m.full_name as member_name
    from public.member_shifts ms
    join public.members m on m.id = ms.member_id and m.deleted_at is null
    join public.seats se on se.id = ms.seat_id
    where ms.library_id = lib and ms.seat_id is not null and today between ms.start_date and ms.end_date),
  active_members as (
    select distinct ms.member_id from public.member_shifts ms join public.members m on m.id = ms.member_id
    where ms.library_id = lib and m.deleted_at is null and today between ms.start_date and ms.end_date),
  lapsed as (
    -- plans that ended in the period (up to yesterday) and were not renewed
    select ms.member_id, m.full_name, s.name as shift_name, ms.end_date
    from public.member_shifts ms join public.members m on m.id = ms.member_id and m.deleted_at is null
    join public.shifts s on s.id = ms.shift_id
    where ms.library_id = lib and ms.end_date between p_from and least(p_to, today - 1))
  select jsonb_build_object(
    'from', p_from, 'to', p_to, 'previous_from', prev_from, 'previous_to', prev_to, 'today', today,

    'current', jsonb_build_object(
      'income', coalesce((select sum(amount) from cur), 0),
      'expenses', coalesce((select sum(amount) from ex where spent_on >= p_from and not is_salary), 0),
      'salaries', coalesce((select sum(amount) from ex where spent_on >= p_from and is_salary), 0),
      'new_members', (select count(*) from cur where kind = 'new'),
      'renewals', (select count(*) from cur where kind = 'renewal'),
      'payments', (select count(*) from cur),
      'paying_members', (select count(distinct member_id) from cur)),
    'previous', jsonb_build_object(
      'income', coalesce((select sum(amount) from prev), 0),
      'expenses', coalesce((select sum(amount) from ex where spent_on <= prev_to and not is_salary), 0),
      'salaries', coalesce((select sum(amount) from ex where spent_on <= prev_to and is_salary), 0),
      'new_members', (select count(*) from prev where kind = 'new'),
      'renewals', (select count(*) from prev where kind = 'renewal'),
      'payments', (select count(*) from prev),
      'paying_members', (select count(distinct member_id) from prev)),

    -- records of the period (newest first)
    'payment_list', coalesce((select jsonb_agg(jsonb_build_object(
        'id', c.id, 'member_id', c.member_id, 'member_name', c.member_name, 'kind', c.kind, 'method', c.method,
        'amount', c.amount, 'paid_at', c.paid_at,
        'shifts', coalesce((select jsonb_agg(distinct l.shift_name) from pay_lines l where l.payment_id = c.id),
                           '[]'::jsonb))
        order by c.paid_at desc) from cur c), '[]'::jsonb),
    'expense_list', coalesce((select jsonb_agg(jsonb_build_object(
        'id', e.id, 'date', e.spent_on, 'category', e.category, 'amount', e.amount, 'note', e.notes,
        'is_salary', e.is_salary) order by e.spent_on desc) from ex e where e.spent_on >= p_from), '[]'::jsonb),

    -- money breakdown
    'by_method', coalesce((select jsonb_agg(jsonb_build_object('key', method, 'amount', total, 'count', n)
        order by total desc) from (select method, sum(amount) total, count(*) n from cur group by method) t),
        '[]'::jsonb),
    'by_kind', coalesce((select jsonb_agg(jsonb_build_object('key', kind, 'amount', total, 'count', n)
        order by total desc) from (select kind, sum(amount) total, count(*) n from cur group by kind) t),
        '[]'::jsonb),
    'by_shift', coalesce((select jsonb_agg(jsonb_build_object('key', shift_name, 'amount', total, 'count', n)
        order by total desc)
        from (select shift_name, sum(amount) total, count(distinct payment_id) n from pay_lines group by shift_name) t),
        '[]'::jsonb),

    -- seat occupancy today, per shift (in the fixed shift order)
    'total_seats', (select count(*) from seats_ok),
    'occupancy', coalesce((select jsonb_agg(jsonb_build_object(
        'shift_id', s.id, 'shift_name', s.name,
        'booked', coalesce((select jsonb_agg(jsonb_build_object('seat_id', b.seat_id, 'seat_label', b.seat_label,
            'member_id', b.member_id, 'member_name', b.member_name) order by b.seat_label)
          from booked_today b where b.shift_id = s.id), '[]'::jsonb))
        order by array_position(array['complete', 'day', 'morning', 'evening', 'night', 'night_phase_1',
          'night_phase_2'], s.type)) from shifts_on s), '[]'::jsonb),
    'empty_seats', coalesce((select jsonb_agg(jsonb_build_object('seat_id', se.id, 'seat_label', se.label)
        order by se.series, se.number)
        from seats_ok se where not exists (select 1 from booked_today b where b.seat_id = se.id)), '[]'::jsonb),

    -- members
    'active_members', (select count(*) from active_members),
    'expiring_soon', coalesce((select jsonb_agg(jsonb_build_object('member_id', ms.member_id,
        'member_name', m.full_name, 'shift_name', s.name, 'end_date', ms.end_date) order by ms.end_date, m.full_name)
        from public.member_shifts ms join public.members m on m.id = ms.member_id and m.deleted_at is null
        join public.shifts s on s.id = ms.shift_id
        where ms.library_id = lib and ms.end_date between today and today + 7), '[]'::jsonb),
    'expired', coalesce((select jsonb_agg(jsonb_build_object('member_id', m.id, 'member_name', m.full_name,
        'end_date', (select max(ms.end_date) from public.member_shifts ms where ms.member_id = m.id))
        order by m.full_name)
        from public.members m where m.library_id = lib and m.deleted_at is null
          and not exists (select 1 from active_members a where a.member_id = m.id)
          and not exists (select 1 from public.member_shifts ms where ms.member_id = m.id and ms.start_date > today)),
        '[]'::jsonb),
    'lapsed', coalesce((select jsonb_agg(jsonb_build_object('member_id', member_id, 'member_name', full_name,
        'shift_name', shift_name, 'end_date', end_date) order by end_date desc) from lapsed), '[]'::jsonb),

    -- last 6 months up to the period end: income vs expenses, and new members
    'months', (select jsonb_agg(jsonb_build_object(
        'month', to_char(g.m, 'YYYY-MM'),
        'income', coalesce((select sum(amount) from public.payments where library_id = lib
          and date_trunc('month', paid_at at time zone 'Asia/Kolkata') = g.m), 0),
        'expenses', coalesce((select sum(amount) from public.expenses where library_id = lib
          and date_trunc('month', spent_on::timestamp) = g.m), 0),
        'new_members', (select count(*) from public.payments where library_id = lib and kind = 'new'
          and date_trunc('month', paid_at at time zone 'Asia/Kolkata') = g.m)) order by g.m)
      from generate_series(date_trunc('month', p_to::timestamp) - interval '5 months',
                           date_trunc('month', p_to::timestamp), interval '1 month') as g (m))
  ) into result;
  return result;
end $$;

revoke execute on function public.library_insights_report(uuid, date, date) from anon, public;
grant execute on function public.library_insights_report(uuid, date, date) to authenticated;
