-- Backend tests: Google accounts and admin by email, member email, lockers, attendance (QR + manual),
-- permanent library delete. Run: select edox_tests.run_attendance_tests();  (always rolls back)
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_attendance_tests() returns void
language plpgsql set search_path = '' as $$
declare
  owner_id uuid := '00000000-0000-4000-8000-0000000000b1';
  admin_id uuid := '00000000-0000-4000-8000-0000000000b2';
  lib uuid;
  m1 uuid;
  m2 uuid;
  locker uuid;
  qr jsonb;
  qr2 jsonb;
  code text;
  r jsonb;
  fails text[] := '{}';
  checks int := 0;
  err text;
begin
  create function pg_temp.expect(cond boolean, label text) returns text[] language sql as
    $f$ select case when coalesce(cond, false) then '{}'::text[] else array[label] end $f$;
  create function pg_temp.refused(sql text, code text) returns boolean language plpgsql as $f$
    begin execute sql; return false; exception when others then return sqlerrm like code || '%'; end $f$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data) values
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'Owner.Test@Gmail.com',
     '{"full_name": "Owner Test"}'),
    (admin_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'edox.test.admin@example.com', '{}');
  insert into public.platform_admins (email, name) values ('edox.test.admin@example.com', 'Test admin');
  insert into public.admin_permissions (admin_id, plans, libraries, payments, settings, announcements, team)
  select id, true, true, true, true, true, true from public.platform_admins where email = 'edox.test.admin@example.com';

  -- Google account: email stored lowercase, name from Google, mobile asked at sign-up.
  checks := checks + 1; fails := fails || pg_temp.expect((select email = 'owner.test@gmail.com' and full_name = 'Owner Test'
    from public.profiles where id = owner_id), 'profile from Google');
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated')::text, true);
  checks := checks + 1; fails := fails || pg_temp.expect((public.get_my_roles() ->> 'needs_mobile')::boolean
    and not (public.get_my_roles() ->> 'is_admin')::boolean, 'new account needs a mobile, not admin');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused('select public.save_my_profile(''12345'')',
    'Enter a valid'), 'bad mobile refused');
  perform public.save_my_profile('9876543210');
  checks := checks + 1; fails := fails || pg_temp.expect(not (public.get_my_roles() ->> 'needs_mobile')::boolean,
    'mobile saved');

  -- Library with GPS, member email rules, locker date.
  lib := public.create_library('QR Library', 'Main Road', 'Patna', 'Owner', 25.6, 85.1);
  execute 'reset role';
  insert into public.lockers (library_id, label) values (lib, 'L1') returning id into locker;
  insert into public.members (library_id, full_name, mobile, gender) values (lib, 'No Mail', '9000000001', 'male');
  checks := checks + 1; fails := fails || pg_temp.expect(exists (select 1 from public.members
    where library_id = lib and mobile = '9000000001' and email is null), 'email optional for a new member');
  insert into public.members (library_id, full_name, mobile, gender, email, locker_id)
  values (lib, 'Asha', '9000000002', 'female', ' Asha@Gmail.COM ', locker) returning id into m1;
  checks := checks + 1; fails := fails || pg_temp.expect((select email = 'asha@gmail.com' and locker_assigned_at is not null
    from public.members where id = m1), 'email lowercase; locker date set');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'insert into public.members (library_id, full_name, mobile, gender, email) values (%L, ''Dup'', ''9000000003'', ''male'', ''ASHA@gmail.com'')', lib),
    'duplicate key'), 'same email twice in one library refused');
  insert into public.members (library_id, full_name, mobile, gender, email)
  values (lib, 'Ravi', '9000000004', 'male', 'ravi@gmail.com') returning id into m2;
  update public.shifts set enabled = true where library_id = lib and type = 'complete';
  insert into public.member_shifts (library_id, member_id, shift_id, start_date, end_date)
  select lib, m1, s.id, current_date - 1, current_date + 30 from public.shifts s where s.library_id = lib and s.type = 'complete';

  -- QR: signed; a changed code is refused; regenerating invalidates the old one.
  perform set_config('role', 'authenticated', true);
  qr := public.get_attendance_qr(lib);
  code := qr ->> 'in_code';
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect(code like 'EDOXATT1.%' and position(lib::text in code) = 0
    and public.attendance_library_for_code(code) = lib and qr ->> 'code' = code
    and public.attendance_library_for_code(qr ->> 'out_code') = lib and qr ->> 'out_code' <> code
    and public.attendance_qr_for_code(code) ->> 'kind' = 'in'
    and public.attendance_qr_for_code(qr ->> 'out_code') ->> 'kind' = 'out', 'signed IN and OUT QRs without raw ids');
  checks := checks + 1; fails := fails || pg_temp.expect(public.attendance_library_for_code(
    left(code, length(code) - 1) || case when right(code, 1) = 'a' then 'b' else 'a' end) is null, 'tampered QR refused');

  -- Scans: OUT before IN refused; replay, distance, not a member, expired, device binding, too soon; IN / OUT.
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.record_qr_attendance(%L, ''asha@gmail.com'', ''phone-1'', ''{}'', 25.6, 85.1, 10, 12, ''nonce-0000000000000'')',
    qr ->> 'out_code'), 'NOT_CHECKED_IN'), 'OUT QR before checking in refused');
  r := public.record_qr_attendance(code, 'Asha@gmail.com', 'phone-1', '{}', 25.6, 85.1, 10, 12, 'nonce-0000000000001');
  checks := checks + 1; fails := fails || pg_temp.expect(r ->> 'action' = 'check_in', 'first scan checks in');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.record_qr_attendance(%L, ''asha@gmail.com'', ''phone-1'', ''{}'', 25.6, 85.1, 10, 12, ''nonce-0000000000001'')', code),
    'REPLAY'), 'replayed request refused');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.record_qr_attendance(%L, ''asha@gmail.com'', ''phone-1'', ''{}'', 25.6, 85.1, 10, 80, ''nonce-0000000000002'')', code),
    'OUT_OF_RANGE'), 'outside the 50 m radius refused');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.record_qr_attendance(%L, ''x@gmail.com'', ''phone-9'', ''{}'', 25.6, 85.1, 10, 5, ''nonce-0000000000003'')', code),
    'NOT_MEMBER'), 'not a member refused');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.record_qr_attendance(%L, ''ravi@gmail.com'', ''phone-2'', ''{}'', 25.6, 85.1, 10, 5, ''nonce-0000000000004'')', code),
    'PLAN_EXPIRED: Plan expired'), 'expired member: "Plan expired"');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.record_qr_attendance(%L, ''asha@gmail.com'', ''phone-OTHER'', ''{}'', 25.6, 85.1, 10, 5, ''nonce-0000000000005'')', code),
    'DEVICE_NOT_ALLOWED'), 'another phone refused');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.record_qr_attendance(%L, ''asha@gmail.com'', ''phone-1'', ''{}'', 25.6, 85.1, 10, 5, ''nonce-0000000000006'')', code),
    'TOO_SOON'), 'scan again within a minute refused');
  update public.attendance set check_in_at = now() - interval '2 hours' where member_id = m1;
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.record_qr_attendance(%L, ''asha@gmail.com'', ''phone-1'', ''{}'', 25.6, 85.1, 10, 5, ''nonce-0000000000008'')', code),
    'ALREADY_IN'), 'IN QR again while checked in refused');
  r := public.record_qr_attendance(qr ->> 'out_code', 'asha@gmail.com', 'phone-1', '{}', 25.6, 85.1, 10, 5, 'nonce-0000000000007');
  checks := checks + 1; fails := fails || pg_temp.expect(r ->> 'action' = 'check_out' and r ->> 'qr' = 'out'
    and (select check_out_at is not null from public.attendance where member_id = m1), 'OUT QR checks out');
  update public.attendance set check_out_at = now() - interval '1 hour' where member_id = m1;
  r := public.record_qr_attendance(code, 'asha@gmail.com', 'phone-1', '{}', 25.6, 85.1, 10, 5, 'nonce-0000000000009');
  checks := checks + 1; fails := fails || pg_temp.expect(r ->> 'action' = 'check_in'
    and (select count(*) from public.attendance where member_id = m1) = 2, 'IN again after OUT: a new visit');
  -- Night shift: checked in yesterday at 23:00, OUT after midnight closes that visit.
  delete from public.attendance where member_id = m1;
  insert into public.attendance (library_id, member_id, day, check_in_at, source)
  values (lib, m1, (now() at time zone 'Asia/Kolkata')::date - 1, now() - interval '3 hours', 'qr');
  r := public.record_qr_attendance(qr ->> 'out_code', 'asha@gmail.com', 'phone-1', '{}', 25.6, 85.1, 10, 5, 'nonce-0000000000010');
  checks := checks + 1; fails := fails || pg_temp.expect(r ->> 'action' = 'check_out', 'night shift: OUT after midnight');

  perform set_config('role', 'authenticated', true);
  qr2 := public.regenerate_attendance_qr(lib);
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect(public.attendance_library_for_code(code) is null
    and public.attendance_library_for_code(qr ->> 'out_code') is null
    and public.attendance_library_for_code(qr2 ->> 'in_code') = lib
    and public.attendance_library_for_code(qr2 ->> 'out_code') = lib
    and exists (select 1 from public.notifications where library_id = lib and title = 'Attendance QRs regenerated'),
    'regenerated: both old QRs stop working, owner notified');

  -- Manual marking: owner yes (logged), others no.
  perform set_config('role', 'authenticated', true);
  r := public.mark_attendance_manual(m2);
  checks := checks + 1; fails := fails || pg_temp.expect(r ->> 'action' = 'check_in' and exists (
    select 1 from public.member_events where member_id = m2 and kind = 'attendance_manual'), 'manual entry logged');
  perform set_config('request.jwt.claims', json_build_object('sub', admin_id, 'role', 'authenticated')::text, true);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format('select public.mark_attendance_manual(%L)', m2),
    'You do not have permission'), 'non-staff cannot mark attendance');

  -- Administration by email; permanent delete.
  checks := checks + 1; fails := fails || pg_temp.expect(public.is_platform_admin()
    and (public.get_my_roles() -> 'permissions' ->> 'team')::boolean, 'admin matched by email');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_delete_library(%L, ''Wrong name'')', lib), 'Type the library name'), 'delete needs the name');
  r := public.admin_delete_library(lib, 'QR Library');
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'members')::int = 3
    and not exists (select 1 from public.libraries where id = lib)
    and not exists (select 1 from public.members where library_id = lib)
    and not exists (select 1 from public.attendance where library_id = lib)
    and exists (select 1 from public.admin_activity_log where action = 'library_deleted'
                and details ->> 'library_name' = 'QR Library'), 'library and its data deleted, logged');

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(array_to_string(fails, ' | '), 'none');
end $$;
revoke all on function edox_tests.run_attendance_tests() from public, anon, authenticated;
