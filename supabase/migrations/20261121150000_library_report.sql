-- "Download Report": one library's income, expenses, staff salaries and active members for a period (India dates).
-- Only the library owner, or Administration (platform admins), can read it; anyone else gets 403 (42501).
-- Staff salaries are the expenses pay_salary records (category "Staff salary", note "<name>, paid up to <date>"), so
-- they are counted under salaries and left out of expenses.

create or replace function public.library_report(p_library uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  result jsonb;
begin
  if not (public.is_library_owner(p_library) or public.is_platform_admin()) then
    raise exception 'Only the library owner or Administration can download this report.' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to < p_from then
    raise exception 'Choose a valid period: the "To" date must be on or after the "From" date.';
  end if;

  with pay as (
    select p.*, coalesce(m.full_name, i.data_snapshot #>> '{member,full_name}') as member_name,
           coalesce(m.mobile, i.data_snapshot #>> '{member,mobile}') as member_mobile,
           i.data_snapshot -> 'items' as items
    from public.payments p
    left join public.members m on m.id = p.member_id
    left join public.invoices i on i.payment_id = p.id
    where p.library_id = p_library and (p.paid_at at time zone 'Asia/Kolkata')::date between p_from and p_to),
  ex as (
    select * from public.expenses where library_id = p_library and spent_on between p_from and p_to)
  select jsonb_build_object(
    'library_name', (select name from public.libraries where id = p_library),
    'summary', jsonb_build_object(
      'income', coalesce((select sum(amount) from pay), 0),
      'expenses', coalesce((select sum(amount) from ex where category <> 'Staff salary'), 0),
      'salaries', coalesce((select sum(amount) from ex where category = 'Staff salary'), 0),
      -- members whose membership (any shift) is running on the last day of the period
      'active_members', (select count(distinct ms.member_id) from public.member_shifts ms
                         join public.members m on m.id = ms.member_id
                         where ms.library_id = p_library and m.deleted_at is null
                           and ms.start_date <= p_to and ms.end_date >= p_to)),
    'payments', coalesce((select jsonb_agg(jsonb_build_object(
        'member_name', pay.member_name,
        'mobile', pay.member_mobile,
        'shift', coalesce((select string_agg(e ->> 'shift_name', ', ') from jsonb_array_elements(pay.items) e),
                          pay.slot_name),
        'seat', coalesce((select string_agg(e ->> 'seat_label', ', ') from jsonb_array_elements(pay.items) e
                          where e ->> 'seat_label' is not null), pay.seat_label),
        'paid_at', pay.paid_at,
        'amount', pay.amount,
        'method', pay.method,
        'start_date', pay.period_start,
        'end_date', pay.period_end) order by pay.paid_at) from pay), '[]'::jsonb),
    'expenses', coalesce((select jsonb_agg(jsonb_build_object(
        'date', ex.spent_on, 'category', ex.category, 'amount', ex.amount, 'note', ex.notes)
        order by ex.spent_on, ex.created_at) from ex where ex.category <> 'Staff salary'), '[]'::jsonb),
    'salaries', coalesce((select jsonb_agg(jsonb_build_object(
        'staff_name', split_part(coalesce(ex.notes, ''), ', paid up to ', 1),
        'date', ex.spent_on,
        'amount', ex.amount,
        'note', case when position(', paid up to ' in coalesce(ex.notes, '')) > 0
                     then 'Paid up to ' || split_part(ex.notes, ', paid up to ', 2) end)
        order by ex.spent_on, ex.created_at) from ex where ex.category = 'Staff salary'), '[]'::jsonb)
  ) into result;
  return result;
end $$;

revoke execute on function public.library_report(uuid, date, date) from anon, public;
grant execute on function public.library_report(uuid, date, date) to authenticated;
