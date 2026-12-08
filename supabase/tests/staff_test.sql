-- Backend tests: staff (team members) are added by mobile number, sign in with that number and get only the
-- permissions the owner gave.
-- Run: select edox_tests.run_staff_tests();  (always rolls back)
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_staff_tests() returns void
language plpgsql set search_path = '' as $$
declare
  owner_id uuid := '00000000-0000-4000-8000-0000000000d1';
  owner2_id uuid := '00000000-0000-4000-8000-0000000000d2';
  staff_id uuid := '00000000-0000-4000-8000-0000000000d3';
  other_id uuid := '00000000-0000-4000-8000-0000000000d4';
  lib uuid;
  lib2 uuid;
  row_id uuid;
  r jsonb;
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
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     '919000000101@phone.edoxlms.app', '{}'),
    (owner2_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     '919000000102@phone.edoxlms.app', '{}');

  -- Owner adds staff by mobile number (before the staff member ever signed up).
  perform pg_temp.as_user(owner_id);
  lib := public.create_library('Shiv Library', 'Main Road', 'Patna', 'Owner One');
  insert into public.library_staff (library_id, name, phone, can_collect_fees)
  values (lib, 'Ravi', '919000000001', true) returning id into row_id;
  checks := checks + 1; fails := fails || pg_temp.expect((select user_id is null and email is null
    from public.library_staff where id = row_id), 'added by mobile, no email needed, not linked yet');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'insert into public.library_staff (library_id, name, phone) values (%L, ''Dup'', ''919000000001'')', lib)),
    'same mobile twice in one library refused');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'insert into public.library_staff (library_id, name, phone) values (%L, ''Bad'', ''12345'')', lib)),
    'invalid mobile refused');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'update public.library_staff set user_id = %L where id = %L', owner_id, row_id)), 'clients cannot link accounts');
  insert into public.expenses (library_id, category, amount, spent_on) values (lib, 'Rent', 5000, current_date);

  -- A second library adds the same mobile: allowed.
  perform pg_temp.as_user(owner2_id);
  lib2 := public.create_library('Ram Library', 'Station Road', 'Patna', 'Owner Two');
  insert into public.library_staff (library_id, name, phone, can_view_insights)
  values (lib2, 'Ravi', '919000000001', true);
  checks := checks + 1; fails := fails || pg_temp.expect(true, 'same mobile in another library allowed');

  -- An email account with the staff member's email is NOT staff (staff are matched by mobile only).
  execute 'reset role';
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data) values
    (other_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'ravi.staff@gmail.com',
     '{"mobile": "9000000001"}');
  update public.library_staff set email = 'ravi.staff@gmail.com' where library_id = lib2;
  perform pg_temp.as_user(other_id);
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(public.get_my_roles() -> 'staff') = 0
    and not public.can_read_library(lib), 'email or contact mobile alone gives no staff access');

  -- The staff member signs up later with that mobile number: both roles appear and the rows are linked.
  execute 'reset role';
  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data) values
    (staff_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     '919000000001@phone.edoxlms.app', '{"full_name": "Ravi"}');
  perform pg_temp.as_user(staff_id);
  r := public.get_my_roles();
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r -> 'staff') = 2
    and jsonb_array_length(r -> 'owned') = 0 and not (r ->> 'needs_phone_login')::boolean
    and r ->> 'mobile' = '9000000001', 'staff of two libraries sees both roles');
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.library_staff
    where user_id = staff_id and linked_at is not null) = 2, 'rows linked to the account on first login');
  perform pg_temp.as_user(staff_id);

  -- Only the given permissions, enforced by the database.
  checks := checks + 1; fails := fails || pg_temp.expect(public.can_read_library(lib)
    and public.can_write_library(lib, 'collect_fees') and not public.can_write_library(lib, 'manage_expenses')
    and not public.can_write_library(lib, 'add_members'), 'only "Collect fees" in Shiv Library');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.expenses where library_id = lib) = 0,
    'expenses hidden without the permission');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'insert into public.expenses (library_id, category, amount, spent_on) values (%L, ''X'', 1, current_date)', lib)),
    'cannot add expenses');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'insert into public.library_staff (library_id, name, phone, can_manage_expenses) values (%L, ''Me'', ''919000000004'', true)',
    lib)), 'staff cannot add team members');
  update public.library_staff set can_manage_expenses = true where library_id = lib;
  checks := checks + 1; fails := fails || pg_temp.expect(not public.has_library_permission(lib, 'manage_expenses'),
    'staff cannot give themselves permissions');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.create_subscription_order(%L, ''renewal'', null, 1, null, ''web'')', lib)),
    'staff cannot pay for the subscription');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.library_staff) = 2,
    'staff see only their own staff rows');
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.my_libraries()) = 2
    and (select (permissions ->> 'collect_fees')::boolean from public.my_libraries() where id = lib),
    'my_libraries lists both libraries with permissions');
  checks := checks + 1; fails := fails || pg_temp.expect(public.actor_name() = 'Ravi', 'activity shows the name');

  -- Owner removes a permission: gone on the next request.
  perform pg_temp.as_user(owner_id);
  update public.library_staff set can_collect_fees = false where id = row_id;
  perform pg_temp.as_user(staff_id);
  checks := checks + 1; fails := fails || pg_temp.expect(not public.has_library_permission(lib, 'collect_fees')
    and public.can_read_library(lib), 'removed permission is gone at once');

  -- Owner removes the staff member: no access at all.
  perform pg_temp.as_user(owner_id);
  delete from public.library_staff where id = row_id;
  perform pg_temp.as_user(staff_id);
  checks := checks + 1; fails := fails || pg_temp.expect(not public.can_read_library(lib)
    and jsonb_array_length(public.get_my_roles() -> 'staff') = 1
    and not exists (select 1 from public.my_libraries() where id = lib), 'removed staff lose the library');

  -- Changing the mobile number unlinks the old account.
  perform pg_temp.as_user(owner2_id);
  update public.library_staff set phone = '919000000099' where library_id = lib2;
  perform pg_temp.as_user(staff_id);
  checks := checks + 1; fails := fails || pg_temp.expect(not public.can_read_library(lib2), 'mobile change unlinks');

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(nullif(array_to_string(fails, ' | '), ''), 'none');
end $$;
revoke all on function edox_tests.run_staff_tests() from public, anon, authenticated;
