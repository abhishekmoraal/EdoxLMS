-- Backend tests: phone number login (login mobile, OTP codes, the sign-in OTP rule, Administration by phone, old email
-- accounts moving to phone, Member App lookups by mobile).
-- Run: select edox_tests.run_phone_login_tests();  (always rolls back)
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_phone_login_tests() returns void
language plpgsql set search_path = '' as $$
declare
  phone_id uuid := '00000000-0000-4000-8000-0000000000e1';
  old_id uuid := '00000000-0000-4000-8000-0000000000e2';
  admin_id uuid := '00000000-0000-4000-8000-0000000000e3';
  lib uuid;
  new_admin uuid;
  o jsonb;
  r jsonb;
  hook jsonb;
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
  create function pg_temp.token(id uuid, method text) returns jsonb language sql as
    $f$ select public.edox_access_token_hook(jsonb_build_object('user_id', id, 'authentication_method', method,
          'claims', jsonb_build_object('sub', id))) $f$;

  update public.app_settings set value = 'false' where key in ('auth_otp_signup', 'auth_otp_signin');

  -- A phone account: the made-up email is not stored as an email; the number is the login mobile.
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, raw_user_meta_data) values
    (phone_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     '919811100001@phone.edoxlms.app', extensions.crypt('Secret123', extensions.gen_salt('bf')),
     '{"full_name": "Meena", "mobile": "9811100001"}');
  checks := checks + 1; fails := fails || pg_temp.expect((select login_mobile = '9811100001' and mobile = '9811100001'
    and email is null and full_name = 'Meena' from public.profiles where id = phone_id), 'phone account profile');
  checks := checks + 1; fails := fails || pg_temp.expect(public.normalize_mobile('+91 98111-00001') = '9811100001'
    and public.normalize_mobile('09811100001') = '9811100001' and public.normalize_mobile('12345') is null,
    'mobile numbers normalised');

  -- Sign-in helpers: no account / password; the password check is for the server only.
  perform set_config('role', 'anon', true);
  checks := checks + 1; fails := fails || pg_temp.expect(public.phone_login_status('9811100001') = 'password'
    and public.phone_login_status('9811100009') = 'not_found', 'login status by mobile');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(
    'select public.phone_password_user(''9811100001'', ''Secret123'')'), 'password check closed to the app');
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect(public.phone_password_user('9811100001', 'Secret123') = phone_id
    and public.phone_password_user('9811100001', 'Wrong123') is null, 'password check right / wrong');

  -- The login mobile cannot be changed by the app.
  perform pg_temp.as_user(phone_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(
    'update public.profiles set login_mobile = ''9811100002'' where id = auth.uid()'), 'login mobile read-only');
  r := public.get_my_roles();
  checks := checks + 1; fails := fails || pg_temp.expect(not (r ->> 'needs_phone_login')::boolean
    and not (r ->> 'needs_mobile')::boolean and r ->> 'mobile' = '9811100001', 'phone account needs nothing more');
  execute 'reset role';

  -- OTP codes: 30 s between codes, 5 an hour, 5 attempts, used once.
  o := public.phone_otp_issue('9811100001', 'signin', 'hash-1');
  checks := checks + 1; fails := fails || pg_temp.expect((o ->> 'ok')::boolean, 'first code issued');
  o := public.phone_otp_issue('9811100001', 'signin', 'hash-2');
  checks := checks + 1; fails := fails || pg_temp.expect(o ->> 'code' = 'WAIT' and (o ->> 'wait_seconds')::int > 0,
    'resend waits 30 seconds');
  r := public.phone_otp_verify('9811100001', 'signin', 'hash-x');
  checks := checks + 1; fails := fails || pg_temp.expect(r ->> 'status' = 'wrong' and (r ->> 'left')::int = 4,
    'wrong code: 4 attempts left');
  checks := checks + 1; fails := fails || pg_temp.expect(public.phone_otp_verify('9811100001', 'signup', 'hash-1')
    ->> 'status' = 'expired', 'a code works only for its purpose');
  r := public.phone_otp_verify('9811100001', 'signin', 'hash-1');
  checks := checks + 1; fails := fails || pg_temp.expect(r ->> 'status' = 'ok', 'right code');
  perform public.phone_otp_finish((r ->> 'id')::bigint, false);
  checks := checks + 1; fails := fails || pg_temp.expect(public.phone_otp_verify('9811100001', 'signin', 'hash-1')
    ->> 'status' = 'ok', 'a failed step (wrong password) keeps the code');
  perform public.phone_otp_finish((r ->> 'id')::bigint, true);
  checks := checks + 1; fails := fails || pg_temp.expect(public.phone_otp_verify('9811100001', 'signin', 'hash-1')
    ->> 'status' = 'expired', 'used once');
  update public.phone_otps set created_at = created_at - interval '1 minute' where mobile = '9811100001';
  o := public.phone_otp_issue('9811100001', 'reset', 'hash-r');
  for i in 1..4 loop perform public.phone_otp_verify('9811100001', 'reset', 'bad'); end loop;
  checks := checks + 1; fails := fails || pg_temp.expect(public.phone_otp_verify('9811100001', 'reset', 'bad')
    ->> 'status' = 'blocked' and public.phone_otp_verify('9811100001', 'reset', 'hash-r') ->> 'status' = 'expired',
    '5 wrong attempts end the code');
  update public.phone_otps set created_at = now() - interval '40 minutes' where mobile = '9811100001';
  insert into public.phone_otps (mobile, purpose, code_hash, created_at, expires_at)
  select '9811100001', 'signin', 'h', now() - interval '35 minutes', now() from generate_series(1, 3);
  checks := checks + 1; fails := fails || pg_temp.expect(public.phone_otp_issue('9811100001', 'signin', 'h')
    ->> 'code' = 'TOO_MANY', 'at most 5 codes an hour');
  update public.phone_otps set expires_at = now() - interval '1 second', created_at = now() - interval '2 hours'
  where mobile = '9811100001';
  perform public.phone_otp_issue('9811100001', 'signin', 'hash-e');
  update public.phone_otps set expires_at = now() - interval '1 second' where code_hash = 'hash-e';
  checks := checks + 1; fails := fails || pg_temp.expect(public.phone_otp_verify('9811100001', 'signin', 'hash-e')
    ->> 'status' = 'expired', 'codes expire');
  perform set_config('role', 'authenticated', true);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused('select * from public.phone_otps')
    and pg_temp.refused('select public.phone_otp_issue(''9811100001'', ''signin'', ''x'')'), 'OTP codes server only');
  execute 'reset role';

  -- Sign-in OTP: a direct password sign-in of a phone account is refused while it is on; refreshes and old email
  -- accounts are not affected.
  insert into auth.users (id, instance_id, aud, role, email, encrypted_password, raw_user_meta_data) values
    (old_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'old.owner@example.com',
     extensions.crypt('OldPass123', extensions.gen_salt('bf')), '{"mobile": "9811100002"}');
  checks := checks + 1; fails := fails || pg_temp.expect(not (pg_temp.token(phone_id, 'password') ? 'error'),
    'OTP off: password sign-in allowed');
  update public.app_settings set value = 'true' where key = 'auth_otp_signin';
  insert into public.app_settings (key, value) values ('auth_otp_signin', 'true') on conflict (key) do nothing;
  hook := pg_temp.token(phone_id, 'password');
  checks := checks + 1; fails := fails || pg_temp.expect(hook -> 'error' ->> 'message' like 'OTP_REQUIRED%',
    'OTP on: password-only sign-in refused');
  checks := checks + 1; fails := fails || pg_temp.expect(not (pg_temp.token(phone_id, 'token_refresh') ? 'error')
    and not (pg_temp.token(phone_id, 'magiclink') ? 'error') and not (pg_temp.token(old_id, 'password') ? 'error'),
    'refresh, server session and old email account allowed');
  update public.app_settings set value = 'false' where key = 'auth_otp_signin';

  -- An old email account: asked to move; moving keeps the account and gives it the login mobile.
  perform pg_temp.as_user(old_id);
  lib := public.create_library('Old Library', 'Main Road', 'Patna', 'Old Owner');
  r := public.get_my_roles();
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'needs_phone_login')::boolean
    and r ->> 'mobile' = '9811100002', 'old email account must move to phone login');
  execute 'reset role';
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data) values
    (admin_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'old.admin@example.com', '{}');
  insert into public.platform_admins (email, name) values ('old.admin@example.com', 'Old admin');
  insert into public.admin_permissions (admin_id, plans, libraries, payments, settings, announcements, team)
  select id, false, true, false, true, false, true from public.platform_admins where email = 'old.admin@example.com';
  perform pg_temp.as_user(admin_id);
  checks := checks + 1; fails := fails || pg_temp.expect(public.is_platform_admin()
    and public.has_admin_permission('settings') and not public.has_admin_permission('plans'),
    'old Administration email row still works before moving');
  execute 'reset role';
  update auth.users set email = public.phone_login_email('9811100003') where id = admin_id;
  perform public.link_phone_login(admin_id);
  update auth.users set email = public.phone_login_email('9811100002') where id = old_id;
  perform public.link_phone_login(old_id);
  checks := checks + 1; fails := fails || pg_temp.expect((select login_mobile = '9811100002' and mobile = '9811100002'
    and email = 'old.owner@example.com' from public.profiles where id = old_id)
    and (select owner_id = old_id from public.libraries where id = lib), 'moved: same account, data kept, email kept');
  checks := checks + 1; fails := fails || pg_temp.expect((select mobile = '9811100003' from public.platform_admins
    where email = 'old.admin@example.com'), 'moved admin: Administration row gets the mobile');
  update public.platform_admins set email = null where email = 'old.admin@example.com';
  perform pg_temp.as_user(admin_id);
  checks := checks + 1; fails := fails || pg_temp.expect(public.is_platform_admin()
    and (public.get_my_roles() ->> 'is_admin')::boolean, 'Administration matched by phone');

  -- Administration team by mobile number.
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(
    'select public.admin_add_admin(''12345'', ''Bad'')'), 'invalid mobile refused');
  new_admin := public.admin_add_admin('+91 98111 00001', 'Meena', '{"libraries": true}');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.admin_list_admins() a
    where a.mobile = '9811100001' and not a.is_me and (a.permissions ->> 'libraries')::boolean) = 1
    and (select a.is_me from public.admin_list_admins() a where a.mobile = '9811100003'), 'admin added by mobile');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(
    'select public.admin_add_admin(''9811100001'', ''Again'')'), 'same mobile twice refused');
  perform pg_temp.as_user(phone_id);
  checks := checks + 1; fails := fails || pg_temp.expect(public.is_platform_admin()
    and public.has_admin_permission('libraries') and not public.has_admin_permission('team'),
    'the new admin signs in with that mobile');
  perform pg_temp.as_user(admin_id);
  perform public.admin_set_permissions(new_admin, '{"libraries": true, "plans": true}');
  checks := checks + 1; fails := fails || pg_temp.expect((select (a.permissions ->> 'plans')::boolean
    from public.admin_list_admins() a where a.id = new_admin), 'permissions changed');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_remove_admin(%L)', public.my_admin_id())), 'cannot remove yourself');
  perform public.admin_remove_admin(new_admin);
  perform pg_temp.as_user(phone_id);
  checks := checks + 1; fails := fails || pg_temp.expect(not public.is_platform_admin(), 'removed admin loses access');
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.admin_activity_log
    where action in ('admin_added', 'admin_removed') and details ->> 'phone' = '919811100001') = 2,
    'admin changes logged with the number');

  -- Settings > Login: saved by Administration, read by every app.
  perform pg_temp.as_user(admin_id);
  perform public.admin_save_settings('{"auth_otp_signup": "true"}');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(
    'select public.admin_save_settings(''{"auth_otp_signin": "maybe"}'')'), 'on / off only');
  perform set_config('role', 'anon', true);
  r := public.get_app_config();
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'auth_otp_signup')::boolean
    and not (r ->> 'auth_otp_signin')::boolean, 'Login settings in the app config');
  execute 'reset role';

  -- Members: email optional, mobile unique per library; the Member App finds them by mobile.
  insert into public.members (library_id, full_name, mobile, gender) values (lib, 'Kiran', '9811100005', 'female');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'insert into public.members (library_id, full_name, mobile, gender) values (%L, ''Dup'', ''9811100005'', ''male'')',
    lib)), 'same member mobile twice refused');
  r := public.memberships_for_mobile('+919811100005');
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r) = 1
    and r -> 0 ->> 'mobile' = '9811100005' and r -> 0 -> 'email' = 'null'::jsonb
    and r -> 0 ->> 'library_name' = 'Old Library', 'memberships by mobile');
  insert into public.attendance (library_id, member_id, day, check_in_at, source)
  select lib, id, (now() at time zone 'Asia/Kolkata')::date, now() - interval '1 hour', 'manual'
  from public.members where mobile = '9811100005' and library_id = lib;
  r := public.member_attendance_history(null, null, null, null, 50, null, '9811100005');
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r -> 'attendance') = 1
    and r -> 'attendance' -> 0 ->> 'mobile' = '9811100005', 'attendance history by mobile');

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(nullif(array_to_string(fails, ' | '), ''), 'none');
end $$;
revoke all on function edox_tests.run_phone_login_tests() from public, anon, authenticated;
