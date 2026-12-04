-- Backend tests: eSSL / ZKTeco machine over ADMS (setup, member IDs, punches -> attendance, access follows the paid
-- plan, fingerprints restored after renewal, Bin, hourly job, privacy). Run: select edox_tests.run_biometric_tests();
-- (always rolls back)
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_biometric_tests() returns void
language plpgsql set search_path = '' as $$
declare
  owner_id uuid := '00000000-0000-4000-8000-0000000000c1';
  staff_id uuid := '00000000-0000-4000-8000-0000000000c2';
  sn text := 'CQZ7232460123';
  lib uuid;
  dev uuid;
  shift uuid;
  m1 uuid;
  m2 uuid;
  r jsonb;
  n int;
  cmd text;
  today date := (now() at time zone 'Asia/Kolkata')::date;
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
  create function pg_temp.pending(p_member uuid) returns text language sql as
    $f$ select string_agg(command, ' | ' order by id) from public.biometric_commands
        where member_id = p_member and status = 'pending' $f$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data) values
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'bio.owner@example.com', '{}'),
    (staff_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'bio.staff@example.com', '{}');
  perform pg_temp.as_user(owner_id);
  lib := public.create_library('Bio Library', 'Main Road', 'Patna', 'Owner');
  execute 'reset role';
  update public.app_settings set value = 'true' where key = 'biometric_setup_allowed';
  update public.shifts set enabled = true where library_id = lib and type = 'complete';
  select id into shift from public.shifts where library_id = lib and type = 'complete';
  insert into public.members (library_id, full_name, mobile, gender, email)
  values (lib, 'Arnav Kumar', '9000002001', 'male', 'arnav.bio@example.com') returning id into m1;
  insert into public.members (library_id, full_name, mobile, gender, email)
  values (lib, 'Isha', '9000002002', 'female', 'isha.bio@example.com') returning id into m2;
  insert into public.member_shifts (library_id, member_id, shift_id, start_date, end_date)
  values (lib, m1, shift, today - 20, today + 10), (lib, m2, shift, today - 20, today + 10);

  -- Setup: serial required, eSSL / ZKTeco only.
  perform pg_temp.as_user(owner_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.save_biometric_device(%L, true, ''eSSL'')', lib), 'serial number')
    and pg_temp.refused(format('select public.save_biometric_device(%L, true, ''Realtime'', null, ''ABC12345'')', lib),
    'Only eSSL and ZKTeco'), 'serial required, only eSSL / ZKTeco');
  r := public.save_biometric_device(lib, true, 'eSSL', 'K90', lower(sn), 'Gate', null, true, 2, true);
  select id into dev from public.biometric_devices where library_id = lib;
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'serial_number') = sn and (r ->> 'status') = 'not_connected'
    and (r ->> 'grace_days')::int = 2 and not (r ? 'att_stamp'), 'saved: serial in capitals, not connected yet');

  -- Member IDs: a number, unique; staff need "Edit member details".
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.set_member_biometric_id(%L, ''A1'')', m1), 'number'), 'ID must be a number');
  r := public.set_member_biometric_id(m1, '005');
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'id') = '5' and (r ->> 'on_machine')::boolean
    and pg_temp.pending(m1) = E'DATA UPDATE USERINFO PIN=5\tName=Arnav Kumar\tPri=0', 'linked: user sent to the machine');
  perform pg_temp.as_user(owner_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.set_member_biometric_id(%L, ''5'')', m2), 'already used by Arnav Kumar'), 'ID used twice refused');
  execute 'reset role';
  insert into public.library_staff (library_id, name, phone, email) values (lib, 'Staff', '919000002003', 'bio.staff@example.com');
  perform pg_temp.as_user(staff_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.set_member_biometric_id(%L, ''9'')', m2), 'permission'), 'staff without Edit members refused');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.get_biometric_device(%L)', lib), 'owner'), 'staff cannot read the machine setup');
  execute 'reset role';

  -- The machine: unknown serial gets nothing; the known one gets its commands, then reports results.
  checks := checks + 1; fails := fails || pg_temp.expect(public.biometric_adms_hello('NOTOURS999', 'v1') is null
    and not exists (select 1 from public.biometric_adms_commands('NOTOURS999')), 'unknown machine gets nothing');
  r := public.biometric_adms_hello(sn, 'Ver 8.0.4.2');
  select string_agg(c.command, ' | ') into cmd from public.biometric_adms_commands(sn) c;
  checks := checks + 1; fails := fails || pg_temp.expect(r is not null and cmd like 'DATA UPDATE USERINFO PIN=5%'
    and (select public.biometric_device_status(last_seen_at) = 'online' and firmware = 'Ver 8.0.4.2'
         from public.biometric_devices where id = dev)
    and not exists (select 1 from public.biometric_commands where device_id = dev and status = 'pending'),
    'machine online, takes its commands');
  perform public.biometric_adms_results(sn, (select jsonb_agg(jsonb_build_object('id', id, 'return', 0))
    from public.biometric_commands where device_id = dev and status = 'sent'));
  checks := checks + 1; fails := fails || pg_temp.expect(not exists (select 1 from public.biometric_commands
    where device_id = dev and status <> 'done'), 'results: done');

  -- Fingerprints enrolled on the machine are kept in EDOX.
  n := public.biometric_adms_upload(sn, 'OPERLOG', '9001', '[]', jsonb_build_array(
    jsonb_build_object('kind', 'USERINFO', 'pin', '5', 'slot', '0', 'data', E'PIN=5\tName=Arnav\tPri=0\tPasswd=\tCard=123'),
    jsonb_build_object('kind', 'FINGERTMP', 'pin', '5', 'slot', '6', 'data', E'PIN=5\tFID=6\tSize=4\tValid=1\tTMP=AAAA')));
  checks := checks + 1; fails := fails || pg_temp.expect(n = 2 and (select count(*) from public.biometric_templates
    where library_id = lib and pin = '5') = 2 and (select op_stamp = '9001' from public.biometric_devices where id = dev),
    'user and fingerprint kept; stamp saved');

  -- Punches: check in, a repeat within 2 minutes is ignored, check out; re-sent logs and unknown IDs.
  n := public.biometric_adms_upload(sn, 'ATTLOG', '100', jsonb_build_array(
    jsonb_build_object('pin', '5', 'time', to_char(today, 'YYYY-MM-DD') || ' 09:00:00'),
    jsonb_build_object('pin', '5', 'time', to_char(today, 'YYYY-MM-DD') || ' 09:01:00'),
    jsonb_build_object('pin', '5', 'time', to_char(today, 'YYYY-MM-DD') || ' 13:30:00'),
    jsonb_build_object('pin', '99', 'time', to_char(today, 'YYYY-MM-DD') || ' 10:00:00'),
    jsonb_build_object('pin', '5', 'time', to_char(today - 400, 'YYYY-MM-DD') || ' 10:00:00'),
    jsonb_build_object('pin', '5', 'time', 'not a time')), '[]');
  perform public.biometric_adms_upload(sn, 'ATTLOG', '100', jsonb_build_array(
    jsonb_build_object('pin', '5', 'time', to_char(today, 'YYYY-MM-DD') || ' 09:00:00')), '[]');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.attendance where member_id = m1) = 1
    and (select (check_in_at at time zone 'Asia/Kolkata')::time = '09:00' and (check_out_at at time zone 'Asia/Kolkata')::time = '13:30'
         and source = 'biometric' from public.attendance where member_id = m1),
    'punches: in 09:00, out 13:30, repeats and old logs ignored');
  perform pg_temp.as_user(owner_id);
  r := public.get_biometric_device(lib);
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect(r -> 'unknown_ids' = '["99"]'::jsonb
    and (r ->> 'next_free_id')::int = 6 and (r ->> 'fingerprints_saved')::int = 1, 'unknown IDs listed, next free ID');

  -- Plan ends (beyond 2 grace days): off the machine. Within grace: stays.
  update public.member_shifts set end_date = today - 1 where member_id = m1;
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.pending(m1) is null
    and (select biometric_on_machine from public.members where id = m1), 'within grace days: stays on the machine');
  update public.member_shifts set end_date = today - 3 where member_id = m1;
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.pending(m1) = 'DATA DELETE USERINFO PIN=5'
    and not (select biometric_on_machine from public.members where id = m1), 'expired: removed from the machine');

  -- Fee paid (renewal): back on the machine with the machine's own user record and the fingerprint.
  update public.member_shifts set end_date = today + 30 where member_id = m1;
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.pending(m1) =
    E'DATA UPDATE USERINFO PIN=5\tName=Arnav\tPri=0\tPasswd=\tCard=123 | DATA UPDATE FINGERTMP PIN=5\tFID=6\tSize=4\tValid=1\tTMP=AAAA'
    and (select biometric_on_machine from public.members where id = m1), 'renewed: user and fingerprint sent back');

  -- Bin: removed; restored: back.
  perform pg_temp.as_user(owner_id);
  perform public.delete_member(m1);
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.pending(m1) = 'DATA DELETE USERINFO PIN=5', 'Bin: removed');
  perform pg_temp.as_user(owner_id);
  perform public.restore_member(m1);
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.pending(m1) like 'DATA UPDATE USERINFO PIN=5%',
    'restored: back on the machine');

  -- The hourly job catches plans that ended without any change.
  alter table public.member_shifts disable trigger member_shifts_biometric;
  update public.member_shifts set end_date = today - 10 where member_id = m1;
  alter table public.member_shifts enable trigger member_shifts_biometric;
  n := public.run_biometric_jobs();
  checks := checks + 1; fails := fails || pg_temp.expect(n = 1 and pg_temp.pending(m1) = 'DATA DELETE USERINFO PIN=5',
    'hourly job removes ended plans');

  -- "Block on expiry" off: expired members stay; "Record attendance" off: punches are not attendance.
  perform pg_temp.as_user(owner_id);
  perform public.save_biometric_device(lib, true, 'eSSL', 'K90', sn, 'Gate', null, false, 2, false);
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((select biometric_on_machine from public.members where id = m1),
    'block on expiry off: back on the machine');
  perform public.biometric_adms_upload(sn, 'ATTLOG', '101', jsonb_build_array(
    jsonb_build_object('pin', '5', 'time', to_char(today, 'YYYY-MM-DD') || ' 18:00:00')), '[]');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.attendance where member_id = m1) = 1,
    'record attendance off: no new visit');

  -- Give IDs to everyone else: after the highest ID used anywhere.
  perform pg_temp.as_user(owner_id);
  n := public.assign_biometric_ids(lib);
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect(n = 1
    and (select biometric_user_id from public.members where id = m2) = '6', 'assign IDs: Isha gets 6');

  -- A member added while the machine is on gets the next ID and is sent to the machine with the first shift.
  insert into public.members (library_id, full_name, mobile, gender, email)
  values (lib, 'Rohit', '9000002004', 'male', 'rohit.bio@example.com') returning id into m2;
  insert into public.member_shifts (library_id, member_id, shift_id, start_date, end_date)
  values (lib, m2, shift, today, today + 30);
  checks := checks + 1; fails := fails || pg_temp.expect((select biometric_user_id from public.members where id = m2) = '7'
    and pg_temp.pending(m2) = E'DATA UPDATE USERINFO PIN=7\tName=Rohit\tPri=0', 'new member: next ID, sent to the machine');

  -- Personal data removed: off the machine, fingerprints deleted from EDOX.
  update public.members set personal_data_removed_at = now() where id = m1;
  checks := checks + 1; fails := fails || pg_temp.expect(not exists (select 1 from public.biometric_templates
    where library_id = lib and pin = '5') and (select biometric_user_id is null from public.members where id = m1),
    'personal data removed: fingerprints deleted');

  -- Privacy: no app user can read fingerprints, commands or punches; backups leave them out.
  perform pg_temp.as_user(owner_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused('select * from public.biometric_templates')
    and pg_temp.refused('select * from public.biometric_commands') and pg_temp.refused('select * from public.biometric_punches')
    and pg_temp.refused(format('select public.biometric_adms_upload(%L, ''ATTLOG'', '''', ''[]'', ''[]'')', sn)),
    'private tables and machine functions closed to app users');
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect(not ('biometric_templates' = any (public.backup_table_list())),
    'fingerprints not in backups');

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(array_to_string(fails, ' | '), 'none');
end $$;
revoke all on function edox_tests.run_biometric_tests() from public, anon, authenticated;
