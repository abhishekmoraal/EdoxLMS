-- Backend tests for subscriptions, extra seats, upgrades, payments, hand-off, roles, devices and limits.
-- Installed as edox_tests.run_subscription_tests() (a private schema, not exposed by the API).
-- Run:  select edox_tests.run_subscription_tests();
-- It always ends with an error "ROLLED BACK. n checks, m failed: ..." so every change it made is undone.
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_subscription_tests() returns void
language plpgsql set search_path = '' as $$
declare
  owner_id uuid := '00000000-0000-4000-8000-0000000000a1';
  admin_id uuid := '00000000-0000-4000-8000-0000000000a2';
  staff_id uuid := '00000000-0000-4000-8000-0000000000a3';
  lib uuid;
  lib2 uuid;
  basic uuid;
  small uuid;
  pro uuid;
  q jsonb;
  r jsonb;
  o uuid;
  o2 uuid;
  sub public.library_subscriptions;
  n int;
  fails text[] := '{}';
  checks int := 0;
  err text;
begin
  create function pg_temp.expect(cond boolean, label text) returns text[] language sql as
    $f$ select case when coalesce(cond, false) then '{}'::text[] else array[label] end $f$;

  -- Users: an owner, an admin with full permissions, a staff number.
  insert into auth.users (id, instance_id, aud, role, phone) values
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '919800000201'),
    (admin_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '919800000202'),
    (staff_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', '919800000203');
  -- Administration is matched by the account email.
  update auth.users set email = 'edox.sub.admin@example.com' where id = admin_id;
  update auth.users set email = '919800000203@phone.edoxlms.app' where id = staff_id; -- staff sign in by mobile
  insert into public.platform_admins (email, name) values ('edox.sub.admin@example.com', 'Test admin');
  insert into public.admin_permissions (admin_id, plans, libraries, payments, settings, announcements, team)
  select id, true, true, true, true, true, true from public.platform_admins where email = 'edox.sub.admin@example.com';
  insert into public.subscription_plans (name, pricing_type, prices, included_seats, allow_extra_seats, extra_seat_fee)
  values ('T Basic', 'base_plus_seat', '{"1": 149, "3": 399, "6": 799, "12": 1499}', 50, true, 2) returning id into basic;
  insert into public.subscription_plans (name, pricing_type, prices, included_seats, allow_extra_seats, extra_seat_fee)
  values ('T Small', 'base_plus_seat', '{"1": 99}', 50, false, 0) returning id into small;
  insert into public.subscription_plans (name, pricing_type, prices, included_seats, allow_extra_seats, extra_seat_fee)
  values ('T Pro', 'base_plus_seat', '{"1": 249, "3": 699}', 100, false, 0) returning id into pro;
  update public.app_settings set value = '3' where key = 'grace_days';

  -- ---------------------------------------------------------------- C. Trial: no seat limit
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated')::text, true);
  lib := public.create_library('Test Library', 'Main Road', 'Patna', 'Owner');
  perform public.add_seats(lib, 'A', 1, 60);
  checks := checks + 1; fails := fails || pg_temp.expect(
    (select count(*) from public.seats where library_id = lib and deleted_at is null) = 60, 'trial has no seat limit');

  -- Trial -> plan: 60 seats on a 50-seat plan needs 10 extra seats, or a bigger plan.
  q := public.quote_subscription(lib, 'new', basic, 1);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'extra_seats')::int = 10
    and (q ->> 'amount')::numeric = 169 and (q ->> 'scheduled')::boolean, 'trial->plan charges 10 extra seats (169)');
  begin
    perform public.quote_subscription(lib, 'new', small, 1);
    fails := fails || 'plan without extra seats must be refused';
  exception when others then
    checks := checks + 1; fails := fails || pg_temp.expect(sqlerrm like '%Choose a bigger plan%', 'bigger plan message');
  end;
  r := public.create_subscription_order(lib, 'new', basic, 1, null, 'web');
  o := (r ->> 'order_id')::uuid;

  -- ---------------------------------------------------------------- D. Payments: failed changes nothing
  execute 'reset role';
  perform public.fail_subscription_order(o, 'Card declined');
  checks := checks + 1; fails := fails || pg_temp.expect(
    (select status from public.subscription_orders where id = o) = 'failed'
    and (select is_trial from public.library_subscriptions where library_id = lib), 'failed payment changes nothing');
  -- Success (bought during the trial: starts when the trial ends).
  begin
    perform public.apply_subscription_order(o, 'pay_test_1', 999);
    fails := fails || 'wrong amount must be refused';
  exception when others then
    checks := checks + 1; fails := fails || pg_temp.expect(sqlerrm like 'AMOUNT_MISMATCH%', 'amount mismatch refused');
  end;
  r := public.apply_subscription_order(o, 'pay_test_1', 16900);
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'applied')::boolean
    and r ->> 'scheduled_at' is not null, 'plan bought in trial is scheduled for the trial end');
  r := public.apply_subscription_order(o, 'pay_test_1', 16900);
  checks := checks + 1; fails := fails || pg_temp.expect(r ->> 'reason' = 'already_applied', 'duplicate webhook ignored');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.scheduled_plan_changes
    where library_id = lib) = 1, 'duplicate webhook does not double-apply');

  -- Trial ends -> the plan starts (job).
  update public.library_subscriptions set ends_at = now() - interval '1 minute' where library_id = lib;
  update public.scheduled_plan_changes set effective_at = now() - interval '1 minute' where library_id = lib;
  perform public.run_subscription_jobs();
  select * into sub from public.library_subscriptions where library_id = lib;
  checks := checks + 1; fails := fails || pg_temp.expect(not sub.is_trial and sub.plan_id = basic
    and sub.included_seats = 50 and sub.extra_seats = 10 and sub.status = 'active', 'scheduled plan starts on time');

  -- ---------------------------------------------------------------- A. Seat limit and extra seats
  perform set_config('role', 'authenticated', true);
  begin
    perform public.add_seats(lib, 'B', 1, 1);
    fails := fails || 'seat 61 must be blocked';
  exception when others then
    checks := checks + 1; fails := fails || pg_temp.expect(sqlerrm like 'SEAT_LIMIT_REACHED%', 'seat limit blocks seat 61');
  end;
  execute 'reset role';
  update public.library_subscriptions set ends_at = now() + interval '30 days' where library_id = lib;
  perform set_config('role', 'authenticated', true);
  q := public.quote_subscription(lib, 'extra_seats', null, null, 1);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'amount')::numeric = 2 and (q ->> 'days')::int = 30
    and q ->> 'message' like 'Your plan is valid until % Extra amount for 1 seat: ₹2.', 'seat 61: 1 x 2 x 30/30 = 2');
  execute 'reset role';
  update public.library_subscriptions set ends_at = now() + interval '15 days' where library_id = lib;
  perform set_config('role', 'authenticated', true);
  q := public.quote_subscription(lib, 'extra_seats', null, null, 1);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'amount')::numeric = 1, 'days left 15: rounded up to 1');
  r := public.create_subscription_order(lib, 'extra_seats', null, null, 1, 'web');
  o := (r ->> 'order_id')::uuid;
  execute 'reset role';
  perform public.apply_subscription_order(o, 'pay_test_2', 100);
  perform set_config('role', 'authenticated', true);
  perform public.add_seats(lib, 'B', 1, 1);
  checks := checks + 1; fails := fails || pg_temp.expect(
    (select count(*) from public.seats where library_id = lib and deleted_at is null) = 61, 'single extra seat bought');
  checks := checks + 1; fails := fails || pg_temp.expect((select period_end from public.subscription_orders where id = o)
    = (select ends_at from public.library_subscriptions where library_id = lib), 'extra seats end with the plan');
  -- Seat 62 later: only that one seat is charged.
  q := public.quote_subscription(lib, 'extra_seats', null, null, 1);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'amount')::numeric = 1
    and (q ->> 'seat_limit')::int = 62, 'seat 62 charges one seat only');

  -- Renewal: plan price + extra seats in use x fee x months (11 extra in use, 3 months).
  q := public.quote_subscription(lib, 'renewal', basic, 3);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'amount')::numeric = 399 + 11 * 2 * 3
    and (q ->> 'starts_at')::timestamptz = (select ends_at from public.library_subscriptions where library_id = lib),
    'renewal includes extra seats in use');

  -- ---------------------------------------------------------------- B. Upgrades
  q := public.quote_subscription(lib, 'upgrade_now', pro, 1);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'forfeits')::boolean
    and q ->> 'message' like '%will not be carried forward or adjusted.', 'upgrade now warns about the remainder');
  r := public.create_subscription_order(lib, 'upgrade_next_cycle', pro, 1, null, 'web');
  o := (r ->> 'order_id')::uuid;
  execute 'reset role';
  perform public.apply_subscription_order(o, 'pay_test_3', 24900);
  select * into sub from public.library_subscriptions where library_id = lib;
  checks := checks + 1; fails := fails || pg_temp.expect(sub.plan_id = basic and exists (
    select 1 from public.scheduled_plan_changes where library_id = lib and status = 'scheduled'
      and effective_at = sub.ends_at), 'upgrade next cycle waits for the end date');
  -- Manual extension: plan AND extra seats extended; the scheduled upgrade moves with it.
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', admin_id, 'role', 'authenticated')::text, true);
  perform public.admin_extend_subscription(lib, p_days => 10);
  execute 'reset role';
  select * into sub from public.library_subscriptions where library_id = lib;
  checks := checks + 1; fails := fails || pg_temp.expect(sub.extra_seats = 11 and sub.ends_at > now() + interval '24 days'
    and (select effective_at from public.scheduled_plan_changes where library_id = lib and status = 'scheduled')
      = sub.ends_at, 'manual extension extends plan and extra seats');
  checks := checks + 1; fails := fails || pg_temp.expect(exists (select 1 from public.admin_activity_log
    where action = 'subscription_extended' and library_id = lib), 'manual extension in the activity log');
  update public.scheduled_plan_changes set effective_at = now() - interval '1 minute' where library_id = lib;
  perform public.run_subscription_jobs();
  select * into sub from public.library_subscriptions where library_id = lib;
  checks := checks + 1; fails := fails || pg_temp.expect(sub.plan_id = pro and sub.included_seats = 100
    and sub.extra_seats = 0, 'upgrade starts on the end date');
  -- Upgrade now: starts today, old remainder forfeited.
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated')::text, true);
  r := public.create_subscription_order(lib, 'upgrade_now', basic, 1, null, 'web');
  o := (r ->> 'order_id')::uuid;
  execute 'reset role';
  perform public.apply_subscription_order(o, 'pay_test_4', ((r ->> 'amount')::numeric * 100)::bigint);
  select * into sub from public.library_subscriptions where library_id = lib;
  checks := checks + 1; fails := fails || pg_temp.expect(sub.plan_id = basic and sub.starts_at > now() - interval '1 minute'
    and sub.ends_at < now() + interval '32 days' and sub.extra_seats = 11, 'upgrade now starts today');
  -- A payment id is applied to one order only.
  perform set_config('role', 'authenticated', true);
  r := public.create_subscription_order(lib, 'extra_seats', null, null, 1, 'web');
  execute 'reset role';
  r := public.apply_subscription_order((r ->> 'order_id')::uuid, 'pay_test_4', null);
  checks := checks + 1; fails := fails || pg_temp.expect(r ->> 'reason' = 'payment_used', 'same payment id never reused');

  -- ---------------------------------------------------------------- C. Grace period, then locked
  update public.library_subscriptions set ends_at = now() - interval '1 day' where library_id = lib;
  perform public.run_subscription_jobs();
  perform set_config('role', 'authenticated', true);
  checks := checks + 1; fails := fails || pg_temp.expect(
    (select status from public.library_subscriptions where library_id = lib) = 'grace'
    and public.can_read_library(lib) and not public.library_is_active(lib), 'grace: read-only');
  begin
    perform public.add_seats(lib, 'C', 1, 1);
    fails := fails || 'grace must refuse changes';
  exception when others then checks := checks + 1;
  end;
  q := public.quote_subscription(lib, 'renewal', basic, 1);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'starts_at')::timestamptz > now() - interval '1 minute',
    'renewal in grace starts today');
  execute 'reset role';
  update public.library_subscriptions set ends_at = now() - interval '5 days' where library_id = lib;
  checks := checks + 1; fails := fails || pg_temp.expect(
    (select status from public.library_subscriptions where library_id = lib) = 'expired', 'after grace: expired');

  -- ---------------------------------------------------------------- E. Payment mode per platform
  update public.library_subscriptions set ends_at = now() + interval '20 days' where library_id = lib;
  update public.app_settings set value = 'off' where key = 'payment_mode_android';
  update public.app_settings set value = 'web' where key = 'payment_mode_ios';
  perform set_config('role', 'authenticated', true);
  begin
    perform public.create_subscription_order(lib, 'extra_seats', null, null, 1, 'android');
    fails := fails || 'android off must refuse';
  exception when others then
    checks := checks + 1; fails := fails || pg_temp.expect(sqlerrm like 'PAYMENTS_OFF%', 'payments off');
  end;
  begin
    perform public.create_subscription_order(lib, 'extra_seats', null, null, 1, 'ios');
    fails := fails || 'ios web must refuse in app';
  exception when others then
    checks := checks + 1; fails := fails || pg_temp.expect(sqlerrm like 'PAY_ON_WEB%', 'payment on web');
  end;
  r := public.create_subscription_order(lib, 'extra_seats', null, null, 1, 'web');
  checks := checks + 1; fails := fails || pg_temp.expect(r ? 'order_id', 'web always pays with Razorpay');

  -- ---------------------------------------------------------------- E. Web hand-off token: once, then never
  execute 'reset role';
  insert into public.web_handoff_tokens (token_hash, user_id, library_id, intent, expires_at)
  values ('hash-ok', owner_id, lib, '{"type": "renewal"}', now() + interval '2 minutes'),
         ('hash-old', owner_id, lib, '{}', now() - interval '1 second');
  checks := checks + 1; fails := fails || pg_temp.expect(public.redeem_handoff_token('hash-ok') ->> 'library_id' = lib::text,
    'hand-off token logs in once');
  checks := checks + 1; fails := fails || pg_temp.expect(public.redeem_handoff_token('hash-ok') is null, 'reused token fails');
  checks := checks + 1; fails := fails || pg_temp.expect(public.redeem_handoff_token('hash-old') is null, 'expired token fails');

  -- ---------------------------------------------------------------- F. Roles
  perform set_config('role', 'authenticated', true);
  insert into public.library_staff (library_id, phone, name, email)
  values (lib, '919800000203', 'Staff', 'edox.sub.staff@example.com');
  r := public.get_my_roles();
  checks := checks + 1; fails := fails || pg_temp.expect(not (r ->> 'is_admin')::boolean
    and jsonb_array_length(r -> 'owned') = 1 and jsonb_array_length(r -> 'staff') = 0, 'owner has one role');
  perform set_config('request.jwt.claims', json_build_object('sub', staff_id, 'role', 'authenticated')::text, true);
  r := public.get_my_roles();
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r -> 'staff') = 1
    and jsonb_array_length(r -> 'owned') = 0, 'staff role');
  perform set_config('request.jwt.claims', json_build_object('sub', admin_id, 'role', 'authenticated')::text, true);
  r := public.get_my_roles();
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'is_admin')::boolean
    and (r -> 'permissions' ->> 'settings')::boolean, 'admin role with permissions');

  -- ---------------------------------------------------------------- F. Device limit (server side)
  execute 'reset role';
  update public.app_settings set value = '3' where key = 'device_limit';
  insert into auth.sessions (id, user_id, created_at, updated_at)
  select gen_random_uuid(), owner_id, now() - make_interval(mins => 10 - g), now() from generate_series(1, 4) g;
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from auth.sessions where user_id = owner_id) = 3
    and (select count(*) from public.user_sessions where user_id = owner_id and end_reason = 'device_limit') = 1,
    'a 4th device logs out the oldest');
  perform set_config('role', 'authenticated', true);
  perform public.admin_save_settings('{"device_limit": "2"}');
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from auth.sessions where user_id = owner_id) = 2,
    'device limit follows the Administration value');
  checks := checks + 1; fails := fails || pg_temp.expect(exists (select 1 from public.admin_activity_log
    where action = 'setting_changed' and before ->> 'device_limit' = '3' and after ->> 'device_limit' = '2'),
    'settings change logged with before / after');

  -- ---------------------------------------------------------------- G / F. Limits, suspension, OTP, permissions
  update public.app_settings set value = '1' where key = 'max_libraries_per_account';
  update public.app_settings set value = '1' where key = 'max_staff_per_library';
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated')::text, true);
  begin
    lib2 := public.create_library('Second', 'Road', null, null);
    fails := fails || 'library limit';
  exception when others then
    checks := checks + 1; fails := fails || pg_temp.expect(sqlerrm like 'LIBRARY_LIMIT%', 'library limit');
  end;
  begin
    insert into public.library_staff (library_id, phone, name, email) values (lib, '919800000209', 'Two', 'two@example.com');
    fails := fails || 'staff limit';
  exception when others then
    checks := checks + 1; fails := fails || pg_temp.expect(sqlerrm like 'STAFF_LIMIT%', 'staff limit');
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', admin_id, 'role', 'authenticated')::text, true);
  perform public.admin_suspend_library(lib, 'Test');
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated')::text, true);
  checks := checks + 1; fails := fails || pg_temp.expect(not public.can_read_library(lib)
    and (select count(*) from public.seats where library_id = lib) = 0, 'suspended library blocked');
  execute 'reset role';
  for n in 1..5 loop perform public.otp_record_failure('919800000201'); end loop;
  checks := checks + 1; fails := fails || pg_temp.expect(public.otp_blocked_until('919800000201') is not null
    and not (public.claim_otp_send('919800000201') ->> 'ok')::boolean, 'OTP wrong attempts block the number');
  update public.admin_permissions ap set settings = false
    where ap.admin_id = (select id from public.platform_admins where email = 'edox.sub.admin@example.com');
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', admin_id, 'role', 'authenticated')::text, true);
  begin
    perform public.admin_save_settings('{"grace_days": "5"}');
    fails := fails || 'admin without settings permission';
  exception when others then
    get stacked diagnostics err = returned_sqlstate;
    checks := checks + 1; fails := fails || pg_temp.expect(err = '42501', 'permission needed for settings');
  end;
  checks := checks + 1; fails := fails || pg_temp.expect(exists (select 1 from public.admin_activity_log
    where action = 'library_suspended' and library_id = lib), 'suspension in the activity log');

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(array_to_string(fails, ' | '), 'none');
end $$;
revoke all on function edox_tests.run_subscription_tests() from public, anon, authenticated;
