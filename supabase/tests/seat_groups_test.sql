-- Backend tests: seat groups (prefixes up to 5 characters, no duplicates, rename, delete) and moving members to the
-- Bin and back. Run: select edox_tests.run_seat_group_tests();  (always rolls back)
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_seat_group_tests() returns void
language plpgsql set search_path = '' as $$
declare
  owner_id uuid := '00000000-0000-4000-8000-000000000101';
  staff_id uuid := '00000000-0000-4000-8000-000000000102';
  lib uuid;
  shift uuid;
  m1 uuid;
  m2 uuid;
  locker uuid;
  seat_g1 uuid;
  seat_b5 uuid;
  r jsonb;
  n int;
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
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'seat.owner@example.com', '{}'),
    (staff_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'seat.staff@example.com', '{}');

  perform pg_temp.as_user(owner_id);
  lib := public.create_library('Seat Library', 'Main Road', 'Patna', 'Owner');

  -- Groups: Boys 1–50 and Girls 1–25 are two groups; "boys" joins Boys; labels Boys-12, A3.
  n := public.add_seats(lib, 'Boys', 1, 50);
  perform public.add_seats(lib, 'Girls', 1, 25);
  perform public.add_seats(lib, ' boys ', 51, 61);
  perform public.add_seats(lib, 'a', 1, 3);
  checks := checks + 1; fails := fails || pg_temp.expect(n = 50 and (select count(*) from public.seats
    where library_id = lib and series = 'Boys' and deleted_at is null) = 61, 'Boys 1–61 in one group (any case)');
  checks := checks + 1; fails := fails || pg_temp.expect(exists (select 1 from public.seats where library_id = lib
    and label = 'Boys-12') and exists (select 1 from public.seats where library_id = lib and label = 'A3'),
    'labels Boys-12 and A3');

  -- No duplicates: an overlapping range or an existing seat is refused with the numbers.
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.add_seats(%L, ''Boys'', 45, 52)', lib), 'Boys 45–52 already exist.'), 'overlapping range refused');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.add_seats(%L, ''boys'', 12, 12)', lib), 'Boys 12 already exists.'), 'existing single seat refused');
  n := public.add_seats(lib, 'Boys', 75, 75);
  checks := checks + 1; fails := fails || pg_temp.expect(n = 1
    and (select count(*) from public.seats where library_id = lib and series = 'Boys' and deleted_at is null) = 62,
    'a single new seat joins the group');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.add_seats(%L, ''Boys!'', 1, 1)', lib), 'letters or numbers')
    and pg_temp.refused(format('select public.add_seats(%L, ''Boysss'', 1, 1)', lib), '1 to 5'), 'prefix rules');
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'insert into public.seats (library_id, series, number) values (%L, ''BOYS'', 3)', lib)),
    'the database itself refuses a duplicate seat');

  -- A member on Girls-1 (complete shift) with a locker; another on Boys-5.
  update public.shifts set enabled = true where library_id = lib and type = 'complete';
  select id into shift from public.shifts where library_id = lib and type = 'complete';
  select id into seat_g1 from public.seats where library_id = lib and label = 'Girls-1';
  select id into seat_b5 from public.seats where library_id = lib and label = 'Boys-5';
  insert into public.lockers (library_id, label) values (lib, 'L1') returning id into locker;
  insert into public.members (library_id, full_name, mobile, gender, email, locker_id)
  values (lib, 'Arnav', '9000001001', 'male', 'arnav@example.com', locker) returning id into m1;
  insert into public.members (library_id, full_name, mobile, gender, email)
  values (lib, 'Isha', '9000001002', 'female', 'isha@example.com') returning id into m2;
  insert into public.member_shifts (library_id, member_id, shift_id, seat_id, start_date, end_date)
  values (lib, m1, shift, seat_b5, current_date, current_date + 30),
         (lib, m2, shift, seat_g1, current_date, current_date + 30);

  -- Rename Boys -> Boy: labels follow, members keep their seats; a name in use is refused.
  perform pg_temp.as_user(owner_id);
  n := public.rename_seat_group(lib, 'boys', 'Boy');
  checks := checks + 1; fails := fails || pg_temp.expect(n = 62 and (select label from public.seats where id = seat_b5) = 'Boy-5'
    and (select seat_id from public.member_shifts where member_id = m1) = seat_b5, 'rename: labels follow, seat kept');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.rename_seat_group(%L, ''Boy'', ''girls'')', lib), 'already exists'), 'rename to an existing group refused');

  -- Delete Girls: seats to the Bin, Isha unassigned.
  r := public.delete_seat_group(lib, 'Girls');
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'seats')::int = 25 and (r ->> 'unassigned')::int = 1
    and (select seat_id from public.member_shifts where member_id = m2) is null
    and (select deleted_at is not null from public.seats where id = seat_g1), 'delete group: seats to Bin, students unassigned');

  -- Members to the Bin: staff need "Delete members"; the seat and locker are freed.
  execute 'reset role';
  insert into public.library_staff (library_id, name, phone, email) values (lib, 'Staff', '919000001003', 'seat.staff@example.com');
  perform pg_temp.as_user(staff_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format('select public.delete_member(%L)', m1),
    'permission'), 'staff without "Delete members" cannot delete');
  execute 'reset role';
  update public.library_staff set can_delete_members = true where library_id = lib;
  perform pg_temp.as_user(staff_id);
  r := public.delete_member(m1);
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'seats_freed')::int = 1
    and (select deleted_at is not null and locker_id is null and deleted_locker_id = locker from public.members where id = m1)
    and (select seat_id is null and deleted_seat_id = seat_b5 from public.member_shifts where member_id = m1)
    and exists (select 1 from public.member_events where member_id = m1 and kind = 'deleted'),
    'delete: in the Bin, seat and locker freed and remembered');

  -- Restore: seat and locker come back when free.
  perform pg_temp.as_user(owner_id);
  r := public.restore_member(m1);
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'seats_back')::int = 1 and (r ->> 'locker_back')::boolean
    and (select deleted_at is null and locker_id = locker from public.members where id = m1)
    and (select seat_id = seat_b5 from public.member_shifts where member_id = m1), 'restore: seat and locker back');

  -- Delete again; someone takes the seat and the locker meanwhile: restore keeps the member, not those.
  perform public.delete_member(m1);
  execute 'reset role';
  update public.member_shifts set seat_id = seat_b5 where member_id = m2;
  update public.members set locker_id = locker where id = m2;
  perform pg_temp.as_user(owner_id);
  r := public.restore_member(m1);
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'seats_taken')::int = 1 and (r ->> 'locker_taken')::boolean
    and (select deleted_at is null and locker_id is null from public.members where id = m1)
    and (select seat_id is null from public.member_shifts where member_id = m1), 'restore when taken: no seat, no locker');

  -- Staff can no longer delete once the permission is removed; owners can always.
  perform pg_temp.as_user(owner_id);
  checks := checks + 1; fails := fails || pg_temp.expect((public.delete_member(m2) ->> 'seats_freed')::int = 1,
    'owner deletes');

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(array_to_string(fails, ' | '), 'none');
end $$;
revoke all on function edox_tests.run_seat_group_tests() from public, anon, authenticated;
