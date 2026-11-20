-- EDOX Library: subscriptions, Administration, devices, daily jobs.

-- -------------------------------------------------------------------- Devices (max 3 sessions)
-- Called right after login: keeps the 3 newest sessions, logs out older ones.
create or replace function public.enforce_device_limit()
returns int language plpgsql security definer set search_path = '' as $$
declare
  removed int;
begin
  if auth.uid() is null then return 0; end if;
  delete from auth.sessions where id in (
    select id from auth.sessions where user_id = auth.uid() order by created_at desc offset 3);
  get diagnostics removed = row_count;
  return removed;
end $$;

-- False once this device's session was removed by a newer login. The app then signs out.
create or replace function public.session_is_active()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from auth.sessions
                 where id = nullif(auth.jwt() ->> 'session_id', '')::uuid and user_id = auth.uid()) $$;

-- -------------------------------------------------------------------- Subscription payments
-- Step 1 (called by the create-payment-link Edge Function with the owner's token): price and record the payment.
create or replace function public.prepare_platform_payment(p_library uuid, p_plan uuid, p_months int,
  p_seats int default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  plan public.subscription_plans;
  current_seats int;
  n int;
  price numeric;
  pay_id uuid;
begin
  if not public.is_library_owner(p_library) then
    raise exception 'Only the library owner can pay for the subscription.';
  end if;
  select * into plan from public.subscription_plans where id = p_plan and is_active;
  if plan.id is null then raise exception 'This plan is not available.'; end if;
  select count(*) into current_seats from public.seats where library_id = p_library and deleted_at is null;
  n := greatest(coalesce(p_seats, 0), current_seats);
  price := public.plan_price(plan, p_months, n);
  if price is null then raise exception 'This plan is not available for % seats and % months.', n, p_months; end if;
  insert into public.platform_payments (library_id, plan_id, plan_name, months, seat_count, amount, source, created_by)
  values (p_library, plan.id, plan.name, p_months, n, price, 'razorpay', auth.uid())
  returning id into pay_id;
  return jsonb_build_object('payment_id', pay_id, 'amount', price, 'plan_name', plan.name, 'months', p_months,
    'seat_count', n, 'library_name', (select name from public.libraries where id = p_library),
    'phone', public.current_phone());
end $$;

-- Step 2 (Razorpay webhook / manual extension): mark paid and extend access. Safe to call twice.
create or replace function public.apply_platform_payment(p_payment uuid, p_razorpay_payment_id text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  pay public.platform_payments;
  lib public.libraries;
  plan public.subscription_plans;
  start_at timestamptz;
  end_at timestamptz;
begin
  select * into pay from public.platform_payments where id = p_payment for update;
  if pay.id is null then raise exception 'Payment not found.'; end if;
  if pay.status = 'paid' then return; end if;
  select * into lib from public.libraries where id = pay.library_id for update;
  select * into plan from public.subscription_plans where id = pay.plan_id;
  start_at := greatest(now(), lib.access_until);
  end_at := start_at + make_interval(months => pay.months);
  update public.platform_payments set status = 'paid', razorpay_payment_id = coalesce(p_razorpay_payment_id,
    razorpay_payment_id), paid_at = now(), period_start = start_at, period_end = end_at where id = pay.id;
  update public.libraries set access_until = end_at,
    is_trial = case when pay.source = 'razorpay' then false else is_trial end,
    plan_id = coalesce(plan.id, plan_id),
    seat_limit = case when plan.id is not null then public.plan_seat_limit(plan, pay.seat_count) else seat_limit end
  where id = lib.id;
  insert into public.notifications (user_id, library_id, kind, title, body)
  values (lib.owner_id, lib.id, 'system', 'Subscription extended',
    format('%s is active until %s.', lib.name, to_char(end_at at time zone 'Asia/Kolkata', 'DD Mon YYYY')));
end $$;

-- -------------------------------------------------------------------- Administration
create or replace function public.admin_dashboard()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  month_start timestamptz := date_trunc('month', now() at time zone 'Asia/Kolkata') at time zone 'Asia/Kolkata';
begin
  if not public.is_platform_admin() then raise exception 'Access denied.'; end if;
  return jsonb_build_object(
    'total_libraries', (select count(*) from public.libraries),
    'on_trial', (select count(*) from public.libraries where is_trial and access_until > now()),
    'paid', (select count(*) from public.libraries where not is_trial and access_until > now()),
    'expired', (select count(*) from public.libraries where access_until <= now()),
    'expiring_soon', (select count(*) from public.libraries
      where access_until > now() and access_until <= now() + interval '7 days'),
    'revenue_this_month', (select coalesce(sum(amount), 0) from public.platform_payments
      where status = 'paid' and paid_at >= month_start),
    'trial_ending', (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
        'owner_phone', p.phone, 'access_until', l.access_until) order by l.access_until), '[]'::jsonb)
      from public.libraries l join public.profiles p on p.id = l.owner_id
      where l.is_trial and l.access_until > now() and l.access_until <= now() + interval '3 days'));
end $$;

create or replace function public.admin_libraries()
returns table (id uuid, name text, address text, location text, owner_name text, owner_phone text,
  plan_name text, is_trial boolean, access_until timestamptz, seat_limit int, seat_count bigint,
  member_count bigint, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then raise exception 'Access denied.'; end if;
  return query
    select l.id, l.name, l.address, l.location, p.full_name, p.phone, sp.name, l.is_trial, l.access_until,
           l.seat_limit,
           (select count(*) from public.seats s where s.library_id = l.id and s.deleted_at is null),
           (select count(*) from public.members m where m.library_id = l.id and m.deleted_at is null),
           l.created_at
    from public.libraries l
    join public.profiles p on p.id = l.owner_id
    left join public.subscription_plans sp on sp.id = l.plan_id
    order by l.created_at desc;
end $$;

-- Extend a library without payment (support, goodwill, offline payment).
create or replace function public.admin_extend_library(p_library uuid, p_months int, p_note text default null)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare
  pay_id uuid;
begin
  if not public.is_platform_admin() then raise exception 'Access denied.'; end if;
  if p_months not between 1 and 24 then raise exception 'Extend by 1 to 24 months.'; end if;
  insert into public.platform_payments (library_id, months, amount, source, note, created_by)
  values (p_library, p_months, 0, 'manual', nullif(trim(p_note), ''), auth.uid())
  returning id into pay_id;
  perform public.apply_platform_payment(pay_id);
  return (select access_until from public.libraries where id = p_library);
end $$;

-- Notification to every library owner (app updates, maintenance ...).
create or replace function public.admin_send_announcement(p_title text, p_body text)
returns int language plpgsql security definer set search_path = '' as $$
declare
  n int;
begin
  if not public.is_platform_admin() then raise exception 'Access denied.'; end if;
  if length(trim(coalesce(p_title, ''))) = 0 or length(trim(coalesce(p_body, ''))) = 0 then
    raise exception 'Write a title and a message.';
  end if;
  insert into public.notifications (user_id, kind, title, body)
  select distinct owner_id, 'platform', trim(p_title), trim(p_body) from public.libraries;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.admin_reply_support(p_message uuid, p_reply text, p_close boolean default true)
returns void language plpgsql security definer set search_path = '' as $$
declare
  msg public.support_messages;
begin
  if not public.is_platform_admin() then raise exception 'Access denied.'; end if;
  update public.support_messages set reply = nullif(trim(p_reply), ''), replied_at = now(),
    status = case when p_close then 'closed' else 'open' end
  where id = p_message returning * into msg;
  if msg.id is null then raise exception 'Message not found.'; end if;
  if msg.reply is not null then
    insert into public.notifications (user_id, library_id, kind, title, body)
    values (msg.user_id, msg.library_id, 'system', 'Reply from EDOX support', msg.reply);
  end if;
end $$;

-- -------------------------------------------------------------------- Daily jobs (pg_cron)
-- 21:00 IST: today's earning, monthly earning and members added, as an in-app notification to each owner.
create or replace function public.send_daily_summaries()
returns int language plpgsql security definer set search_path = '' as $$
declare
  template text;
  today date := public.today_ist();
  month_start date := date_trunc('month', public.today_ist()::timestamp)::date;
  lib record;
  today_amount numeric;
  month_amount numeric;
  added int;
  n int := 0;
begin
  select value into template from public.app_settings where key = 'daily_summary_template';
  for lib in select id, name, owner_id from public.libraries where access_until > now() loop
    select coalesce(sum(amount) filter (where (paid_at at time zone 'Asia/Kolkata')::date = today), 0),
           coalesce(sum(amount), 0),
           count(*) filter (where kind = 'new' and (paid_at at time zone 'Asia/Kolkata')::date = today)
      into today_amount, month_amount, added
    from public.payments
    where library_id = lib.id and (paid_at at time zone 'Asia/Kolkata')::date >= month_start;
    insert into public.notifications (user_id, library_id, kind, title, body)
    values (lib.owner_id, lib.id, 'daily_summary', 'Daily summary - ' || lib.name,
      replace(replace(replace(replace(coalesce(template, ''),
        '{library_name}', lib.name),
        '{today_earning}', '₹' || to_char(today_amount, 'FM99,99,99,990')),
        '{monthly_earning}', '₹' || to_char(month_amount, 'FM99,99,99,990')),
        '{members_added}', added::text));
    n := n + 1;
  end loop;
  return n;
end $$;

-- 02:00 IST: empty the bin after 1 month, delete personal data of members expired for more than 1 month
-- (their payments stay, without personal data, for revenue and insights), and drop old notifications.
create or replace function public.purge_old_records()
returns void language plpgsql security definer set search_path = '' as $$
begin
  delete from public.members where deleted_at is not null and deleted_at < now() - interval '1 month';
  delete from public.members where deleted_at is null and plan_end < public.today_ist() - interval '1 month';
  delete from public.seats where deleted_at is not null and deleted_at < now() - interval '1 month';
  delete from public.notifications where created_at < now() - interval '3 months';
  update public.platform_payments set status = 'cancelled'
  where status = 'created' and created_at < now() - interval '2 days';
end $$;

select cron.schedule('edox-daily-summary', '30 15 * * *', 'select public.send_daily_summaries()');
select cron.schedule('edox-daily-cleanup', '30 20 * * *', 'select public.purge_old_records()');

-- -------------------------------------------------------------------- Function privileges
-- Signed-out visitors can call nothing; internal functions are not callable from the app.
revoke execute on all functions in schema public from anon, public;
grant execute on all functions in schema public to authenticated;
revoke execute on function public.apply_platform_payment(uuid, text) from authenticated;
grant execute on function public.apply_platform_payment(uuid, text) to service_role;
revoke execute on function public.send_daily_summaries() from authenticated;
revoke execute on function public.purge_old_records() from authenticated;
revoke execute on function public.handle_auth_user() from authenticated;
alter default privileges in schema public revoke execute on functions from anon, public;
