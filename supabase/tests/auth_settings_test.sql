-- Backend tests: Administration > Authentication settings, the Google sign-in hook, the sign-up limit and changing
-- a library's plan dates. Run: select edox_tests.run_auth_settings_tests();  (always rolls back)
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_auth_settings_tests() returns void
language plpgsql set search_path = '' as $$
declare
  owner_id uuid := '00000000-0000-4000-8000-0000000000e1';
  admin_id uuid := '00000000-0000-4000-8000-0000000000e2';
  lib uuid;
  c jsonb;
  r jsonb;
  ok boolean;
  n int;
  fails text[] := '{}';
  checks int := 0;
begin
  create function pg_temp.expect(cond boolean, label text) returns text[] language sql as
    $f$ select case when coalesce(cond, false) then '{}'::text[] else array[label] end $f$;
  create function pg_temp.refused(sql text) returns boolean language plpgsql as $f$
    begin execute sql; return false; exception when others then return true; end $f$;
  create function pg_temp.as_user(id uuid) returns void language plpgsql as $f$
    begin
      perform set_config('role', 'authenticated', true);
      perform set_config('request.jwt.claims', json_build_object('sub', id, 'role', 'authenticated')::text, true);
    end $f$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data) values
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'owner.e@example.com', '{}'),
    (admin_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'admin.e@example.com', '{}');
  insert into public.platform_admins (email, name) values ('admin.e@example.com', 'Test admin');
  insert into public.admin_permissions (admin_id, plans, libraries, payments, settings, announcements, team)
  select id, false, true, true, true, false, false from public.platform_admins where email = 'admin.e@example.com';
  update public.app_settings set value = 'true' where key = 'auth_require_email_verification';
  update public.app_settings set value = 'false' where key = 'auth_show_google';

  -- Settings: readable before sign-in, safe defaults, saved only by Administration, every change logged.
  perform set_config('role', 'anon', true);
  c := public.get_app_config();
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((c ->> 'auth_require_email_verification')::boolean
    and not (c ->> 'auth_show_google')::boolean, 'defaults: verification on, Google hidden');
  perform pg_temp.as_user(owner_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(
    'select public.admin_save_settings(''{"auth_show_google": "true"}'')'), 'non-admin cannot change them');
  perform pg_temp.as_user(admin_id);
  perform public.admin_save_settings('{"auth_show_google": "true", "auth_require_email_verification": "false"}');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(
    'select public.admin_save_settings(''{"auth_show_google": "maybe"}'')'), 'only on / off');
  execute 'reset role';
  c := public.get_app_config();
  checks := checks + 1; fails := fails || pg_temp.expect(not (c ->> 'auth_require_email_verification')::boolean
    and (c ->> 'auth_show_google')::boolean, 'admin turned them around');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.admin_activity_log
    where action = 'setting_changed' and details ->> 'setting' in ('auth_show_google', 'auth_require_email_verification')
      and created_at > now() - interval '1 minute') = 2, 'both changes in the activity log');

  -- Google sign-in hook: blocked while hidden; password sign-ins and token refreshes always pass.
  r := public.edox_access_token_hook('{"authentication_method": "oauth", "claims": {}}');
  checks := checks + 1; fails := fails || pg_temp.expect(not r ? 'error', 'Google allowed while shown');
  update public.app_settings set value = 'false' where key = 'auth_show_google';
  r := public.edox_access_token_hook('{"authentication_method": "oauth", "claims": {}}');
  checks := checks + 1; fails := fails || pg_temp.expect((r -> 'error' ->> 'http_code')::int = 403,
    'Google refused while hidden');
  r := public.edox_access_token_hook('{"authentication_method": "password", "claims": {"a": 1}}');
  checks := checks + 1; fails := fails || pg_temp.expect(not r ? 'error' and r -> 'claims' ->> 'a' = '1',
    'password sign-in unchanged');
  r := public.edox_access_token_hook('{"authentication_method": "token_refresh", "claims": {}}');
  checks := checks + 1; fails := fails || pg_temp.expect(not r ? 'error', 'token refresh unchanged');

  -- Sign-up limit: 5 an hour per address.
  for n in 1..5 loop ok := public.claim_signup_slot('test-hash'); end loop;
  checks := checks + 1; fails := fails || pg_temp.expect(ok and not public.claim_signup_slot('test-hash')
    and public.claim_signup_slot('other-hash'), 'sixth sign-up in an hour refused');

  -- Plan dates: reduce, extend, validation, log, notification.
  perform pg_temp.as_user(owner_id);
  lib := public.create_library('Date Library', 'Main Road', 'Patna', 'Owner');
  execute 'reset role';
  update public.library_subscriptions set starts_at = now() - interval '10 days', ends_at = now() + interval '30 days',
    extra_seats = 4 where library_id = lib;
  insert into public.subscription_plans (name, pricing_type, prices, included_seats, allow_extra_seats, extra_seat_fee)
  values ('E Plan', 'base_plus_seat', '{"1": 99}', 50, true, 2);
  insert into public.scheduled_plan_changes (library_id, plan_id, months, included_seats, effective_at, status)
  select lib, id, 1, 50, now() + interval '30 days', 'scheduled' from public.subscription_plans where name = 'E Plan';
  perform pg_temp.as_user(admin_id);
  r := public.admin_set_plan_dates(lib, (now() at time zone 'Asia/Kolkata')::date - 10,
    (now() at time zone 'Asia/Kolkata')::date + 23, 'Reduced for testing');
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'days')::int = -7
    and r ->> 'duration_label' = '−7 days', 'reduce by 7 days');
  checks := checks + 1; fails := fails || pg_temp.expect((select (ends_at at time zone 'Asia/Kolkata')::date
      = (now() at time zone 'Asia/Kolkata')::date + 23 and extra_seats = 4 from public.library_subscriptions
      where library_id = lib)
    and (select (access_until at time zone 'Asia/Kolkata')::date from public.libraries where id = lib)
      = (now() at time zone 'Asia/Kolkata')::date + 23, 'plan and library end date moved; extra seats kept');
  checks := checks + 1; fails := fails || pg_temp.expect(not exists (select 1 from public.scheduled_plan_changes
    where library_id = lib and status = 'scheduled'
      and effective_at <> (select ends_at from public.library_subscriptions where library_id = lib)),
    'scheduled plan change moves with the end date');
  checks := checks + 1; fails := fails || pg_temp.expect(exists (select 1 from public.admin_activity_log
    where action = 'subscription_reduced' and library_id = lib and details ->> 'note' = 'Reduced for testing'
      and before ->> 'end' is not null and after ->> 'end' is not null)
    and not exists (select 1 from public.admin_activity_log where action = 'subscription_extended' and library_id = lib),
    'reduction logged once with old and new dates');
  checks := checks + 1; fails := fails || pg_temp.expect(exists (select 1 from public.notifications
    where library_id = lib and user_id = owner_id and title = 'Plan dates changed'), 'owner notified');

  perform pg_temp.as_user(admin_id);
  r := public.admin_set_plan_dates(lib, (now() at time zone 'Asia/Kolkata')::date - 10,
    (now() at time zone 'Asia/Kolkata')::date + 53);
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'days')::int = 30
    and r ->> 'duration_label' = '+30 days', 'extend by 30 days');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_set_plan_dates(%L, current_date, current_date - 1)', lib)), 'end before start refused');
  r := public.admin_set_plan_dates(lib, (now() at time zone 'Asia/Kolkata')::date - 40,
    (now() at time zone 'Asia/Kolkata')::date - 2);
  checks := checks + 1; fails := fails || pg_temp.expect(r ->> 'status' in ('grace', 'expired'),
    'an end date in the past ends access');
  execute 'reset role';
  update public.admin_permissions ap set payments = false
    where ap.admin_id = (select id from public.platform_admins where email = 'admin.e@example.com');
  perform pg_temp.as_user(admin_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_set_plan_dates(%L, current_date, current_date + 5)', lib)), 'needs the Payments permission');
  perform pg_temp.as_user(owner_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_set_plan_dates(%L, current_date, current_date + 500)', lib)), 'owners cannot change dates');

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(array_to_string(fails, ' | '), 'none');
end $$;
revoke all on function edox_tests.run_auth_settings_tests() from public, anon, authenticated;
