-- Backend tests: plan offers (server price, targeting, scheduling, validation, notifications, usage report).
-- Run: select edox_tests.run_offer_tests();  (always rolls back)
create schema if not exists edox_tests;
revoke all on schema edox_tests from public, anon, authenticated;
create or replace function edox_tests.run_offer_tests() returns void
language plpgsql set search_path = '' as $$
declare
  owner1 uuid := '00000000-0000-4000-8000-0000000000f1';
  owner2 uuid := '00000000-0000-4000-8000-0000000000f2';
  admin_id uuid := '00000000-0000-4000-8000-0000000000f3';
  plan uuid;
  lib1 uuid;
  lib2 uuid;
  offer uuid;
  later uuid;
  q jsonb;
  r jsonb;
  o uuid;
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

  -- Real offers on the project would change the prices below: hide them (rolled back with the rest).
  update public.plan_offers set removed_at = now() where removed_at is null;

  insert into auth.users (id, instance_id, aud, role, email, raw_user_meta_data) values
    (owner1, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'o1.offer@example.com', '{}'),
    (owner2, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'o2.offer@example.com', '{}'),
    (admin_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'a.offer@example.com', '{}');
  insert into public.platform_admins (email, name) values ('a.offer@example.com', 'Offer admin');
  insert into public.admin_permissions (admin_id, plans, libraries, payments, settings, announcements, team)
  select id, true, true, true, false, false, false from public.platform_admins where email = 'a.offer@example.com';
  insert into public.subscription_plans (name, pricing_type, prices, included_seats, allow_extra_seats, extra_seat_fee,
    is_active)
  values ('O Plan', 'base_plus_seat', '{"1": 249, "12": 1999}', 1, true, 5, true) returning id into plan;

  perform pg_temp.as_user(owner1);
  lib1 := public.create_library('Offer One', 'Main Road', 'Patna', 'Owner One');
  perform public.add_seats(lib1, 'A', 1, 3); -- 3 seats on a 1-seat plan: 2 extra seats
  perform pg_temp.as_user(owner2);
  lib2 := public.create_library('Offer Two', 'Main Road', 'Patna', 'Owner Two');
  execute 'reset role';
  -- Library two already has a paid plan (not on trial).
  update public.library_subscriptions set is_trial = false, plan_id = plan, included_seats = 1, ends_at = now() + interval '20 days'
  where library_id = lib2;

  -- Validation (Administration, "Plans" permission).
  perform pg_temp.as_user(admin_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_save_offer(null, %L, ''{"1": 249}'', null, null, now() + interval ''5 days'', ''all'', null, true)',
    plan), 'less than the normal price'), 'offer price must be below the normal price');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_save_offer(null, %L, ''{"1": 0}'', null, null, now() + interval ''5 days'', ''all'', null, true)',
    plan), 'more than'), 'offer price must be above 0');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_save_offer(null, %L, ''{"3": 500}'', null, null, now() + interval ''5 days'', ''all'', null, true)',
    plan), 'not sold'), 'only periods the plan sells');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_save_offer(null, %L, ''{"1": 199}'', null, null, now() - interval ''1 hour'', ''all'', null, true)',
    plan), 'future'), 'end date must be in the future');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_save_offer(null, %L, ''{"1": 199}'', null, null, now() + interval ''5 days'', ''selected'', null, true)',
    plan), 'at least one library'), 'selected needs libraries');

  -- An active offer for all libraries, 1 month only; owners notified.
  offer := public.admin_save_offer(null, plan, '{"1": 199}', 'New offer', null, now() + interval '5 days', 'all', null, true);
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from public.notifications
    where title = 'New offer: O Plan' and library_id in (lib1, lib2)) = 2, 'owners notified when it starts');
  checks := checks + 1; fails := fails || pg_temp.expect(exists (select 1 from public.admin_activity_log
    where action = 'offer_created' and details ->> 'plan' = 'O Plan'), 'creation logged');

  -- Server price: offer for 1 month, normal for 12; extra seats keep their own price.
  perform pg_temp.as_user(owner1);
  q := public.quote_subscription(lib1, 'new', plan, 1);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'plan_price')::numeric = 199
    and (q ->> 'normal_plan_price')::numeric = 249 and (q ->> 'offer_id')::uuid = offer
    and (q ->> 'extra_amount')::numeric = 10 and (q ->> 'amount')::numeric = 209, 'offer price charged; extra seats unchanged');
  q := public.quote_subscription(lib1, 'new', plan, 12);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'plan_price')::numeric = 1999 and q ->> 'offer_id' is null,
    'a period without an offer price keeps its normal price');
  r := public.create_subscription_order(lib1, 'new', plan, 1, null, 'web');
  o := (r ->> 'order_id')::uuid;
  execute 'reset role';
  checks := checks + 1; fails := fails || pg_temp.expect((select offer_id = offer and normal_plan_price = 249
    and plan_price = 199 and amount = 209 from public.subscription_orders where id = o), 'order records the offer');
  perform pg_temp.as_user(owner2);
  q := public.quote_subscription(lib2, 'renewal', plan, 1);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'plan_price')::numeric = 199, 'renewals get the offer too');
  checks := checks + 1; fails := fails || pg_temp.expect(jsonb_array_length(public.library_plan_offers(lib2)) = 1
    and (select count(*) from public.plan_offers where removed_at is null) = 1, 'libraries read the active offer');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'insert into public.plan_offers (plan_id, offer_prices, ends_at) values (%L, ''{"1": 1}'', now() + interval ''1 day'')',
    plan)), 'libraries cannot write offers');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_save_offer(null, %L, ''{"1": 99}'', null, null, now() + interval ''5 days'', ''all'', null, true)',
    plan)), 'only Administration creates offers');

  -- One offer per plan at a time; a later one can be scheduled. Scheduled offers are hidden from libraries.
  perform pg_temp.as_user(admin_id);
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_save_offer(null, %L, ''{"1": 149}'', null, now() + interval ''2 days'', now() + interval ''9 days'', ''all'', null, true)',
    plan), 'already has an offer'), 'overlapping offers refused');
  later := public.admin_save_offer(null, plan, '{"12": 1499}', 'Diwali', now() + interval '10 days',
    now() + interval '20 days', 'selected', array[lib2], true);
  r := public.admin_plan_offers(plan);
  checks := checks + 1; fails := fails || pg_temp.expect((select count(*) from jsonb_array_elements(r) e
    where e ->> 'status' = 'scheduled') = 1 and (select count(*) from jsonb_array_elements(r) e
    where e ->> 'status' = 'active') = 1, 'Administration sees Active and Scheduled');

  -- Remove the active offer: normal price again. Then start the scheduled one (selected library only).
  perform public.admin_remove_offer(offer);
  perform pg_temp.as_user(owner1);
  q := public.quote_subscription(lib1, 'new', plan, 1);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'plan_price')::numeric = 249 and q ->> 'offer_id' is null,
    'removed offer: normal price');
  execute 'reset role';
  update public.plan_offers set starts_at = now() - interval '1 minute' where id = later;
  n := public.run_plan_offer_jobs();
  checks := checks + 1; fails := fails || pg_temp.expect(n = 1 and (select notified_at is not null from public.plan_offers
    where id = later) and public.run_plan_offer_jobs() = 0, 'scheduled offer notifies its library once when it starts');
  perform pg_temp.as_user(owner1);
  q := public.quote_subscription(lib1, 'new', plan, 12);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'plan_price')::numeric = 1999
    and jsonb_array_length(public.library_plan_offers(lib1)) = 0, 'not targeted: normal price, offer not shown');
  perform pg_temp.as_user(owner2);
  q := public.quote_subscription(lib2, 'renewal', plan, 12);
  checks := checks + 1; fails := fails || pg_temp.expect((q ->> 'plan_price')::numeric = 1499, 'targeted library gets it');

  -- Usage report.
  execute 'reset role';
  update public.subscription_orders set status = 'paid', paid_at = now() where id = o;
  perform pg_temp.as_user(admin_id);
  r := public.admin_offer_report(offer);
  checks := checks + 1; fails := fails || pg_temp.expect((r ->> 'libraries_paid')::int = 1
    and (r ->> 'revenue')::numeric = 209 and (r ->> 'savings')::numeric = 50
    and r -> 'payments' -> 0 ->> 'library_name' = 'Offer One', 'usage report');
  checks := checks + 1; fails := fails || pg_temp.expect(pg_temp.refused(format(
    'select public.admin_save_offer(%L, %L, ''{"1": 150}'', null, null, now() + interval ''5 days'', ''all'', null, true)',
    offer, plan), 'ended or was removed'), 'a removed offer cannot be edited');

  raise exception 'ROLLED BACK. % checks, % failed: %', checks, coalesce(array_length(fails, 1), 0),
    coalesce(array_to_string(fails, ' | '), 'none');
end $$;
revoke all on function edox_tests.run_offer_tests() from public, anon, authenticated;
