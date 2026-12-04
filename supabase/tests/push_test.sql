-- Backend tests: push device tokens (RLS, register / move / remove, 10 per account) and the notification trigger.
-- Run: select edox_tests.run_push_tests();  (always rolls back)
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_push_tests() returns void
language plpgsql set search_path = '' as $$
declare
  a uuid := '00000000-0000-4000-8000-0000000000a1';
  b uuid := '00000000-0000-4000-8000-0000000000b1';
  lib uuid;
  other_lib uuid;
  n int;
  queued bigint;
  fails text[] := '{}';
  checks int := 0;
begin
  create function pg_temp.expect(cond boolean, label text) returns text[] language sql as
    $f$ select case when coalesce(cond, false) then '{}'::text[] else array[label] end $f$;
  create function pg_temp.refused(sql text, msg text default '') returns boolean language plpgsql as $f$
    begin execute sql; return false; exception when others then return sqlerrm like '%' || msg || '%'; end $f$;
  create function pg_temp.as_user(id uuid) returns void language plpgsql as $f$
    begin
      perform set_config('role', 'authenticated', true);
      perform set_config('request.jwt.claims', json_build_object('sub', id, 'role', 'authenticated')::text, true);
    end $f$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data) values
    (a, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'push.a@example.com', '{}'),
    (b, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'push.b@example.com', '{}');
  perform pg_temp.as_user(a);
  lib := public.create_library('Push Library', 'Main Road', 'Patna', 'Owner A');
  perform pg_temp.as_user(b);
  other_lib := public.create_library('Other Library', 'Main Road', 'Patna', 'Owner B');

  -- Register: own token with own library; someone else's library is not stored.
  perform pg_temp.as_user(a);
  perform public.register_device_token('token-a-android-0123456789', 'android', lib);
  perform public.register_device_token('token-a-web-0123456789abc', 'web', other_lib);
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.device_tokens) = 2
    and (select library_id from public.device_tokens where token = 'token-a-android-0123456789') = lib
    and (select library_id from public.device_tokens where token = 'token-a-web-0123456789abc') is null,
    'register: own tokens, only own libraries');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(
    'select public.register_device_token(''short'', ''android'', null)', 'Invalid')
    and pg_temp.refused('select public.register_device_token(''token-x-0123456789abcdef'', ''windows'', null)',
    'Unknown platform'), 'bad token or platform refused');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(
    'insert into public.device_tokens (user_id, platform, token) values (auth.uid(), ''android'', ''token-direct-0123456789'')'),
    'no direct insert (only the function)');

  -- RLS: B sees none of A's tokens and cannot delete them.
  perform pg_temp.as_user(b);
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.device_tokens) = 0,
    'other users cannot see tokens');
  delete from public.device_tokens;
  perform public.unregister_device_token('token-a-android-0123456789');
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.device_tokens where user_id = a) = 2,
    'other users cannot remove tokens');

  -- A shared phone: B signs in on A's device, the token moves to B.
  perform pg_temp.as_user(b);
  perform public.register_device_token('token-a-android-0123456789', 'android', other_lib);
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((select user_id = b and library_id = other_lib
    from public.device_tokens where token = 'token-a-android-0123456789'), 'token moves to the new account');

  -- Logout removes it; at most 10 devices per account.
  perform pg_temp.as_user(b);
  perform public.unregister_device_token('token-a-android-0123456789');
  for n in 1..12 loop
    perform public.register_device_token('token-many-' || lpad(n::text, 12, '0'), 'android', null);
  end loop;
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect(not exists (select 1 from public.device_tokens
    where token = 'token-a-android-0123456789'), 'logout removes the token');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.device_tokens where user_id = b) = 10,
    'at most 10 devices per account');

  -- A new notification for someone with a device is queued for send_push; it is saved either way.
  select count(*) into queued from net.http_request_queue;
  insert into public.notifications (user_id, library_id, kind, title, body)
  values (a, lib, 'system', 'Test', 'Push test');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from net.http_request_queue) = queued + 1
    and exists (select 1 from public.notifications where user_id = a and title = 'Test'), 'notification queued as push');
  delete from public.device_tokens where user_id = a;
  select count(*) into queued from net.http_request_queue;
  insert into public.notifications (user_id, kind, title, body) values (a, 'system', 'No device', 'Push test');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from net.http_request_queue) = queued,
    'no device: nothing queued');
  checks := checks + 1; fails := fails || pg_temp.expect(not ('device_tokens' = any (public.backup_table_list())),
    'device tokens are not in backups');

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(array_to_string(fails, ' | '), 'none');
end $$;
revoke all on function edox_tests.run_push_tests() from public, anon, authenticated;
