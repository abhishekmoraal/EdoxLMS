-- Backend tests: announcements for the EDOX member app (member_announcements Edge Function).
-- Run: select edox_tests.run_member_announcement_tests();  (always rolls back)
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_member_announcement_tests() returns void
language plpgsql set search_path = '' as $$
declare
  owner_id uuid := '00000000-0000-4000-8000-0000000000e1';
  lib uuid;
  r jsonb;
  marker timestamptz := now() - interval '10 minutes';
  fails text[] := '{}';
  checks int := 0;
begin
  create function pg_temp.expect(cond boolean, label text) returns text[] language sql as
    $f$ select case when coalesce(cond, false) then '{}'::text[] else array[label] end $f$;
  -- This test's rows only (the project may have real announcements too).
  create function pg_temp.mine(list jsonb, library uuid) returns jsonb language sql as
    $f$ select coalesce(jsonb_agg(x order by n), '[]'::jsonb) from jsonb_array_elements(list) with ordinality t(x, n)
        where x ->> 'library_id' = library::text $f$;
  create function pg_temp.refused(sql text) returns boolean language plpgsql as $f$
    begin execute sql; return false; exception when others then return true; end $f$;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data) values
    (owner_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'ann.owner@example.com', '{}');
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated')::text, true);
  lib := public.create_library('Announce Library', 'Main Road', 'Patna', 'Owner');
  execute 'reset role';

  insert into public.announcements (library_id, message, created_at) values
    (lib, 'Old (40 days)', now() - interval '40 days'),
    (lib, 'Second', now() - interval '5 minutes'),
    (lib, 'First', now() - interval '20 minutes'),
    (lib, 'Third', now() - interval '1 minute');

  checks := checks + 1; fails := fails || pg_temp.expect(public.announcements_since(null) = '[]'::jsonb,
    'since is required');
  r := pg_temp.mine(public.announcements_since(now() - interval '1 year'), lib);
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r) = 4
    and r -> 0 ->> 'message' = 'Old (40 days)' and r -> 3 ->> 'message' = 'Third',
    'everything after since, oldest first');
  checks := checks + 1; fails := fails || pg_temp.expect(r -> 0 ->> 'library_name' = 'Announce Library'
    and (r -> 0 ->> 'library_id')::uuid = lib and r -> 0 ? 'id' and r -> 0 ? 'created_at',
    'each one has id, library_id, library_name, message, created_at');

  r := pg_temp.mine(public.announcements_since(marker), lib);
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r) = 2 and r -> 0 ->> 'message' = 'Second',
    'since: only newer ones');
  r := public.announcements_since(now() - interval '1 year', 2);
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(r) = 2
    and (r -> 0 ->> 'created_at')::timestamptz <= (r -> 1 ->> 'created_at')::timestamptz, 'limit keeps the oldest');
  r := pg_temp.mine(public.announcements_since(now()), lib);
  checks := checks + 1; fails := fails || pg_temp.expect(r = '[]'::jsonb, 'nothing new: empty list');

  -- A suspended library's announcements are skipped.
  update public.libraries set suspended_at = now(), suspended_reason = 'Test' where id = lib;
  r := pg_temp.mine(public.announcements_since(now() - interval '1 year'), lib);
  checks := checks + 1; fails := fails || pg_temp.expect(r = '[]'::jsonb, 'suspended library skipped');
  update public.libraries set suspended_at = null, suspended_reason = null where id = lib;
  checks := checks + 1; fails := fails || pg_temp.expect(not exists (select 1 from jsonb_array_elements(
    public.announcements_since(now() - interval '1 year')) e where e ? 'sent_by' or e ? 'member_id' or e ? 'email'),
    'no member data in the answer');

  perform set_config('role', 'authenticated', true);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused('select public.announcements_since(null)'),
    'app users cannot call it');
  execute 'reset role';

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(array_to_string(fails, ' | '), 'none');
end $$;
revoke all on function edox_tests.run_member_announcement_tests() from public, anon, authenticated;
