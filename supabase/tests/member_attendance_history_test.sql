-- Backend tests: a member's attendance history for the EDOX Member App (member_attendance_history).
-- Run: select edox_tests.run_member_attendance_history_tests();  (always rolls back)
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_member_attendance_history_tests() returns void
language plpgsql set search_path = '' as $$
declare
  owner_id uuid := '00000000-0000-4000-8000-0000000000d1';
  lib_a uuid;
  lib_b uuid;
  asha_a uuid;
  asha_b uuid;
  ravi uuid;
  today date := (now() at time zone 'Asia/Kolkata')::date;
  r jsonb;
  r2 jsonb;
  fails text[] := '{}';
  checks int := 0;
begin
  create function pg_temp.expect(cond boolean, label text) returns text[] language sql as
    $f$ select case when coalesce(cond, false) then '{}'::text[] else array[label] end $f$;
  create function pg_temp.refused(sql text) returns boolean language plpgsql as $f$
    begin execute sql; return false; exception when others then return true; end $f$;
  create function pg_temp.at(d date, t time) returns timestamptz language sql as
    $f$ select (d + t) at time zone 'Asia/Kolkata' $f$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data) values
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'hist.owner@example.com', '{}');
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated')::text, true);
  lib_a := public.create_library('History A', 'Main Road', 'Patna', 'Owner');
  lib_b := public.create_library('History B', 'Main Road', 'Patna', 'Owner');
  execute 'reset role';
  insert into public.members (library_id, full_name, mobile, gender, email)
  values (lib_a, 'Asha', '9000003001', 'female', 'asha.hist@example.com') returning id into asha_a;
  insert into public.members (library_id, full_name, mobile, gender, email)
  values (lib_b, 'Asha', '9000003002', 'female', 'asha.hist@example.com') returning id into asha_b;
  insert into public.members (library_id, full_name, mobile, gender, email)
  values (lib_a, 'Ravi', '9000003003', 'male', 'ravi.hist@example.com') returning id into ravi;

  insert into public.attendance (library_id, member_id, day, check_in_at, check_out_at, source) values
    (lib_a, asha_a, today, pg_temp.at(today, '09:02:11'), pg_temp.at(today, '13:40:52'), 'qr'),
    (lib_a, asha_a, today - 1, pg_temp.at(today - 1, '10:00:00'), null, 'qr'),
    (lib_b, asha_b, today - 3, pg_temp.at(today - 3, '08:00:00'), pg_temp.at(today - 3, '10:30:00'), 'manual'),
    (lib_a, asha_a, today - 40, pg_temp.at(today - 40, '09:00:00'), pg_temp.at(today - 40, '12:00:00'), 'qr'),
    (lib_a, ravi, today, pg_temp.at(today, '09:00:00'), null, 'qr');

  checks := checks + 1; fails := fails || pg_temp.expect(public.member_attendance_history('nobody@example.com') is null,
    'unknown email: not found');

  r := public.member_attendance_history(' Asha.Hist@Example.com ');
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r -> 'attendance') = 3
    and not (r ->> 'has_more')::boolean, 'last 30 days, both libraries, older visit left out');
  checks := checks + 1; fails := fails || pg_temp.expect((r -> 'attendance' -> 0 ->> 'date')::date = today
    and (r -> 'attendance' -> 2 ->> 'date')::date = today - 3
    and r -> 'attendance' -> 2 ->> 'library_name' = 'History B', 'newest first, with the library name');
  checks := checks + 1; fails := fails || pg_temp.expect(
    r -> 'attendance' -> 0 ->> 'check_in_at' = to_char(today, 'YYYY-MM-DD') || 'T09:02:11+05:30'
    and r -> 'attendance' -> 0 ->> 'check_out_at' = to_char(today, 'YYYY-MM-DD') || 'T13:40:52+05:30'
    and (r -> 'attendance' -> 0 ->> 'duration_minutes')::int = 278
    and r -> 'attendance' -> 0 ->> 'status' = 'present', 'India time, duration, status present');
  checks := checks + 1; fails := fails || pg_temp.expect(r -> 'attendance' -> 1 -> 'check_out_at' = 'null'::jsonb
    and r -> 'attendance' -> 1 -> 'duration_minutes' = 'null'::jsonb, 'not checked out yet: nulls');
  checks := checks + 1; fails := fails || pg_temp.expect(not exists (select 1 from jsonb_array_elements(r -> 'attendance') e
    where (e ->> 'id')::uuid in (select id from public.attendance where member_id = ravi)), 'only this member''s visits');

  r := public.member_attendance_history('asha.hist@example.com', lib_a);
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r -> 'attendance') = 2, 'one library only');
  checks := checks + 1; fails := fails || pg_temp.expect(
    public.member_attendance_history('ravi.hist@example.com', lib_b) is null, 'not a member of that library: not found');

  r := public.member_attendance_history('asha.hist@example.com', null, null, null, 2);
  r2 := public.member_attendance_history('asha.hist@example.com', null, null, null, 2,
    (r -> 'attendance' -> 1 ->> 'check_in_at')::timestamptz);
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r -> 'attendance') = 2
    and (r ->> 'has_more')::boolean and jsonb_array_length(r2 -> 'attendance') = 1 and not (r2 ->> 'has_more')::boolean
    and (r2 -> 'attendance' -> 0 ->> 'date')::date = today - 3, 'paging with limit and before');

  r := public.member_attendance_history('asha.hist@example.com', null, today - 60, today);
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r -> 'attendance') = 4, 'from / to range');
  r := public.member_attendance_history('asha.hist@example.com', null, null, null, 500);
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r -> 'attendance') = 3, 'limit capped at 100');

  perform set_config('role', 'authenticated', true);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(
    'select public.member_attendance_history(''asha.hist@example.com'')'), 'app users cannot call it');
  execute 'reset role';

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(nullif(array_to_string(fails, ' | '), ''), 'none');
end $$;
revoke all on function edox_tests.run_member_attendance_history_tests() from public, anon, authenticated;
