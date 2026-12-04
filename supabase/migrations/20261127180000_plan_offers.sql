-- Plan offers: a lower price for a plan, for a time window, for all or some libraries. No coupon codes.
-- * One offer price per period the plan sells (offer_prices {"1": 199, "12": 1499}); a period without an offer
--   price keeps its normal price. Each offer price is above 0 and below the normal price of that period.
-- * Active = not removed and starts_at <= now() < ends_at. Before starts_at it is "Scheduled" (hidden from
--   libraries); after ends_at the plan is back to its normal price. Ended and removed offers stay as history.
-- * At most one offer per plan at any moment (windows of a plan's offers never overlap).
-- * Target: all libraries, libraries on the free trial, expired libraries, or selected libraries. The server checks
--   eligibility when it prices an order (price_subscription), so the app's price is never trusted.
-- * The offer applies to the plan price only (first payment, renewal, upgrades); extra seats keep their own price.
-- * Each order stores the offer used, the normal plan price and the plan price charged.

-- ==================================================================== Table and RLS
create table public.plan_offers (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.subscription_plans (id) on delete cascade,
  offer_prices jsonb not null,
  label text,
  starts_at timestamptz not null default now(),
  ends_at timestamptz not null,
  target text not null default 'all' check (target in ('all', 'trial', 'expired', 'selected')),
  target_libraries uuid[] not null default '{}',
  notify boolean not null default true,
  notified_at timestamptz,
  removed_at timestamptz,
  removed_by uuid references public.profiles (id) on delete set null,
  created_by uuid references public.profiles (id) on delete set null,
  created_by_name text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at > starts_at),
  check (jsonb_typeof(offer_prices) = 'object')
);
create index plan_offers_plan_idx on public.plan_offers (plan_id, starts_at, ends_at);
alter table public.plan_offers enable row level security;
revoke all on public.plan_offers from anon, authenticated;
grant select on public.plan_offers to authenticated;
-- Administration reads every offer (history). Signed-in users read active offers for all libraries; targeted offers
-- reach a library only through library_plan_offers (eligibility checked). Writes only through the admin functions.
create policy plan_offers_select on public.plan_offers for select to authenticated
  using (public.is_platform_admin()
    or (removed_at is null and starts_at <= now() and now() < ends_at and target = 'all'));

-- ==================================================================== Helpers
-- The library may use the offer (target rule), evaluated now.
create or replace function public.offer_targets_library(o public.plan_offers, p_library uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select case o.target
    when 'all' then true
    when 'selected' then p_library = any (o.target_libraries)
    when 'trial' then exists (select 1 from public.library_subscriptions s where s.library_id = p_library and s.is_trial)
    when 'expired' then exists (select 1 from public.library_subscriptions s
                                where s.library_id = p_library and s.ends_at <= now())
    else false end $$;
revoke all on function public.offer_targets_library(public.plan_offers, uuid) from public, anon, authenticated;

-- The plan's active offer for this library, or null.
create or replace function public.active_offer_for(p_plan uuid, p_library uuid) returns public.plan_offers
language sql stable security definer set search_path = '' as $$
  select o.* from public.plan_offers o
  where o.plan_id = p_plan and o.removed_at is null and o.starts_at <= now() and now() < o.ends_at
    and public.offer_targets_library(o, p_library)
  order by o.starts_at desc limit 1 $$;
revoke all on function public.active_offer_for(uuid, uuid) from public, anon, authenticated;

-- "Active", "Scheduled", "Ended" or "Removed".
create or replace function public.offer_status(o public.plan_offers) returns text
language sql stable set search_path = '' as $$
  select case when o.removed_at is not null then 'removed'
              when now() < o.starts_at then 'scheduled'
              when now() >= o.ends_at then 'ended'
              else 'active' end $$;

-- ==================================================================== Server price (the only price that is charged)
alter table public.subscription_orders
  add column offer_id uuid references public.plan_offers (id) on delete set null,
  add column normal_plan_price numeric,
  add column plan_price numeric;
create index subscription_orders_offer_idx on public.subscription_orders (offer_id) where offer_id is not null;

do $$ declare d text := pg_get_functiondef('public.price_subscription'::regproc); begin
  d := replace(d, $q$  has_change boolean;
begin$q$, $q$  has_change boolean;
  offer public.plan_offers;
  normal_price numeric;
begin$q$);
  d := replace(d, $q$  if base is null then raise exception '% is not sold for % months.', pl.name, p_months; end if;$q$,
    $q$  if base is null then raise exception '% is not sold for % months.', pl.name, p_months; end if;
  -- Plan offer: its price for this period, if the library is targeted and the offer is active now.
  normal_price := base;
  offer := public.active_offer_for(pl.id, p_library);
  if offer.id is not null and (offer.offer_prices ->> p_months::text) is not null
     and (offer.offer_prices ->> p_months::text)::numeric < base then
    base := (offer.offer_prices ->> p_months::text)::numeric;
  else
    offer := null;
  end if;$q$);
  d := replace(d, $q$'plan_price', base, 'extra_amount', extra_amount, 'amount', base + extra_amount,$q$,
    $q$'plan_price', base, 'normal_plan_price', normal_price, 'offer_id', offer.id, 'offer_label', offer.label,
    'offer_ends_at', offer.ends_at, 'extra_amount', extra_amount, 'amount', base + extra_amount,$q$);
  if position('active_offer_for' in d) = 0 or position('normal_plan_price' in d) = 0 then
    raise exception 'price_subscription patch did not apply';
  end if;
  execute d;
end $$;

do $$ declare d text := pg_get_functiondef('public.create_subscription_order'::regproc); begin
  d := replace(d, $q$status, source, platform, period_start, period_end, created_by)$q$,
    $q$status, source, platform, period_start, period_end, created_by, offer_id, normal_plan_price, plan_price)$q$);
  d := replace(d, $q$(q ->> 'starts_at')::timestamptz, (q ->> 'ends_at')::timestamptz, auth.uid())$q$,
    $q$(q ->> 'starts_at')::timestamptz, (q ->> 'ends_at')::timestamptz, auth.uid(),
    (q ->> 'offer_id')::uuid, (q ->> 'normal_plan_price')::numeric, (q ->> 'plan_price')::numeric)$q$);
  if position('normal_plan_price' in d) = 0 then raise exception 'create_subscription_order patch did not apply'; end if;
  execute d;
end $$;

-- ==================================================================== Library side
-- Active offers this library may use (the owner's Plans / Reactivate / Upgrade screens).
create or replace function public.library_plan_offers(p_library uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_library_owner(p_library) then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'plan_id', o.plan_id, 'label', o.label,
      'offer_prices', o.offer_prices, 'starts_at', o.starts_at, 'ends_at', o.ends_at) order by o.ends_at)
    from public.plan_offers o join public.subscription_plans p on p.id = o.plan_id and p.is_active
    where o.removed_at is null and o.starts_at <= now() and now() < o.ends_at
      and public.offer_targets_library(o, p_library)), '[]'::jsonb);
end $$;
revoke all on function public.library_plan_offers(uuid) from public, anon;
grant execute on function public.library_plan_offers(uuid) to authenticated;

-- ==================================================================== Notifications when an offer starts
-- In-app notification to the owners of the targeted libraries (once per offer, if Administration chose it).
create or replace function public.notify_plan_offer(p_offer uuid) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  o public.plan_offers;
  p public.subscription_plans;
  cheapest text;
  n int;
begin
  select * into o from public.plan_offers where id = p_offer for update;
  if o.id is null or not o.notify or o.notified_at is not null or public.offer_status(o) <> 'active' then
    return 0;
  end if;
  select * into p from public.subscription_plans where id = o.plan_id;
  select format('%s from ₹%s (was ₹%s)', case key when '1' then '1 month' when '12' then '1 year'
      else key || ' months' end, value, p.prices ->> key)
  into cheapest from jsonb_each_text(o.offer_prices) order by key::int limit 1;
  insert into public.notifications (user_id, library_id, kind, title, body)
  select l.owner_id, l.id, 'platform', coalesce(nullif(o.label, ''), 'Offer') || ': ' || p.name,
    format('%s. Offer ends on %s.', cheapest, to_char(o.ends_at at time zone 'Asia/Kolkata', 'DD Mon YYYY, HH12:MI AM'))
  from public.libraries l
  where l.suspended_at is null and public.offer_targets_library(o, l.id);
  get diagnostics n = row_count;
  update public.plan_offers set notified_at = now() where id = o.id;
  return n;
end $$;
revoke all on function public.notify_plan_offer(uuid) from public, anon, authenticated;

-- Scheduled offers notify when they start (pg_cron, every 5 minutes).
create or replace function public.run_plan_offer_jobs() returns integer
language plpgsql security definer set search_path = '' as $$
declare
  o record;
  total int := 0;
begin
  for o in select id from public.plan_offers
           where notify and notified_at is null and removed_at is null and starts_at <= now() and now() < ends_at loop
    total := total + public.notify_plan_offer(o.id);
  end loop;
  return total;
end $$;
revoke all on function public.run_plan_offer_jobs() from public, anon, authenticated;
select cron.schedule('edox-plan-offers', '*/5 * * * *', $cron$ select public.run_plan_offer_jobs() $cron$);

-- ==================================================================== Administration
-- Create (p_offer null) or edit an offer. Needs the "Plans" permission. Returns the offer id.
create or replace function public.admin_save_offer(p_offer uuid, p_plan uuid, p_prices jsonb, p_label text,
  p_starts timestamptz, p_ends timestamptz, p_target text, p_libraries uuid[], p_notify boolean)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  pl public.subscription_plans;
  old public.plan_offers;
  saved public.plan_offers;
  clean jsonb := '{}'::jsonb;
  k text;
  v text;
  normal numeric;
  starts timestamptz;
  libs uuid[] := coalesce(p_libraries, '{}');
  clash public.plan_offers;
begin
  perform public.require_admin_permission('plans');
  perform pg_advisory_xact_lock(hashtext('plan_offer:' || coalesce(p_plan::text, '')));
  select * into pl from public.subscription_plans where id = p_plan;
  if pl.id is null then raise exception 'Plan not found.'; end if;
  if p_offer is not null then
    select * into old from public.plan_offers where id = p_offer and plan_id = p_plan for update;
    if old.id is null or old.removed_at is not null or old.ends_at <= now() then
      raise exception 'This offer has ended or was removed. Create a new offer.';
    end if;
  end if;

  -- Offer prices: one or more periods the plan sells, each above 0 and below the normal price.
  if p_prices is null or jsonb_typeof(p_prices) <> 'object' then raise exception 'Enter an offer price.'; end if;
  for k, v in select key, value #>> '{}' from jsonb_each(p_prices) loop
    continue when v is null or trim(v) = '';
    if k not in ('1', '3', '6', '12') then raise exception 'Unknown period %.', k; end if;
    normal := public.plan_period_price(pl, k::int);
    if normal is null then raise exception '% is not sold for % months.', pl.name, k; end if;
    if v !~ '^[0-9]+(\.[0-9]{1,2})?$' or v::numeric <= 0 then
      raise exception 'The offer price for % months must be more than ₹0.', k;
    end if;
    if v::numeric >= normal then
      raise exception 'The offer price for % months must be less than the normal price (₹%).', k, normal;
    end if;
    clean := clean || jsonb_build_object(k, round(v::numeric, 2));
  end loop;
  if clean = '{}'::jsonb then raise exception 'Enter an offer price for at least one period.'; end if;

  -- Dates: a running offer keeps its start; otherwise it starts now or later. The end is in the future.
  if old.id is not null and old.starts_at <= now() then
    starts := old.starts_at;
  else
    starts := greatest(coalesce(p_starts, now()), now());
  end if;
  if p_ends is null or p_ends <= now() then raise exception 'The end date must be in the future.'; end if;
  if p_ends <= starts then raise exception 'The end must be after the start.'; end if;

  if p_target is null or p_target not in ('all', 'trial', 'expired', 'selected') then
    raise exception 'Choose who gets the offer.';
  end if;
  if p_target = 'selected' then
    if cardinality(libs) = 0 then raise exception 'Choose at least one library.'; end if;
  else
    libs := '{}';
  end if;

  -- One offer per plan at any moment.
  select * into clash from public.plan_offers o
  where o.plan_id = p_plan and o.removed_at is null and o.id is distinct from p_offer and o.ends_at > now()
    and tstzrange(o.starts_at, o.ends_at) && tstzrange(starts, p_ends)
  limit 1;
  if clash.id is not null then
    raise exception '% already has an offer from % to %. Edit or remove it first.', pl.name,
      to_char(clash.starts_at at time zone 'Asia/Kolkata', 'DD Mon YYYY'),
      to_char(clash.ends_at at time zone 'Asia/Kolkata', 'DD Mon YYYY');
  end if;

  if old.id is null then
    insert into public.plan_offers (plan_id, offer_prices, label, starts_at, ends_at, target, target_libraries, notify,
      created_by, created_by_name)
    values (p_plan, clean, nullif(trim(coalesce(p_label, '')), ''), starts, p_ends, p_target, libs,
      coalesce(p_notify, true), auth.uid(), public.admin_display_name())
    returning * into saved;
    perform public.log_admin_action('offer_created', null, jsonb_build_object('plan', pl.name, 'label', saved.label,
      'prices', clean, 'starts', starts, 'ends', p_ends, 'target', p_target, 'libraries', cardinality(libs)));
  else
    update public.plan_offers set offer_prices = clean, label = nullif(trim(coalesce(p_label, '')), ''),
      starts_at = starts, ends_at = p_ends, target = p_target, target_libraries = libs,
      notify = coalesce(p_notify, notify), updated_at = now()
    where id = old.id returning * into saved;
    perform public.log_admin_action('offer_edited', null, jsonb_build_object('plan', pl.name, 'label', saved.label),
      jsonb_build_object('prices', old.offer_prices, 'starts', old.starts_at, 'ends', old.ends_at, 'target', old.target),
      jsonb_build_object('prices', clean, 'starts', starts, 'ends', p_ends, 'target', p_target));
  end if;
  -- An offer that starts now tells the libraries now (scheduled ones: run_plan_offer_jobs).
  perform public.notify_plan_offer(saved.id);
  return saved.id;
end $$;
revoke all on function public.admin_save_offer(uuid, uuid, jsonb, text, timestamptz, timestamptz, text, uuid[], boolean)
  from public, anon;
grant execute on function public.admin_save_offer(uuid, uuid, jsonb, text, timestamptz, timestamptz, text, uuid[], boolean)
  to authenticated;

-- Remove an active or scheduled offer: the plan is back to its normal price at once.
create or replace function public.admin_remove_offer(p_offer uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  o public.plan_offers;
begin
  perform public.require_admin_permission('plans');
  select * into o from public.plan_offers where id = p_offer for update;
  if o.id is null then raise exception 'Offer not found.'; end if;
  if o.removed_at is not null or o.ends_at <= now() then raise exception 'This offer has already ended.'; end if;
  update public.plan_offers set removed_at = now(), removed_by = auth.uid(), updated_at = now() where id = o.id;
  perform public.log_admin_action('offer_removed', null, jsonb_build_object('plan',
    (select name from public.subscription_plans where id = o.plan_id), 'label', o.label, 'prices', o.offer_prices,
    'ends', o.ends_at));
end $$;
revoke all on function public.admin_remove_offer(uuid) from public, anon;
grant execute on function public.admin_remove_offer(uuid) to authenticated;

-- Every offer (newest first) with its status and usage: the plan list badges and the history.
create or replace function public.admin_plan_offers(p_plan uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', o.id, 'plan_id', o.plan_id, 'plan_name', p.name, 'offer_prices', o.offer_prices, 'label', o.label,
      'starts_at', o.starts_at, 'ends_at', o.ends_at, 'target', o.target, 'target_libraries', o.target_libraries,
      'notify', o.notify, 'notified_at', o.notified_at, 'removed_at', o.removed_at, 'created_by_name', o.created_by_name,
      'created_at', o.created_at, 'status', public.offer_status(o),
      'libraries_paid', (select count(distinct so.library_id) from public.subscription_orders so
                         where so.offer_id = o.id and so.status = 'paid'),
      'revenue', (select coalesce(sum(so.amount), 0) from public.subscription_orders so
                  where so.offer_id = o.id and so.status = 'paid'))
      order by o.created_at desc)
    from public.plan_offers o join public.subscription_plans p on p.id = o.plan_id
    where p_plan is null or o.plan_id = p_plan), '[]'::jsonb);
end $$;
revoke all on function public.admin_plan_offers(uuid) from public, anon;
grant execute on function public.admin_plan_offers(uuid) to authenticated;

-- Usage of one offer: libraries that paid with it, total revenue, and each payment.
create or replace function public.admin_offer_report(p_offer uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  return jsonb_build_object(
    'libraries_paid', (select count(distinct library_id) from public.subscription_orders
                       where offer_id = p_offer and status = 'paid'),
    'revenue', (select coalesce(sum(amount), 0) from public.subscription_orders where offer_id = p_offer and status = 'paid'),
    'savings', (select coalesce(sum(normal_plan_price - plan_price), 0) from public.subscription_orders
                where offer_id = p_offer and status = 'paid'),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('library_id', so.library_id, 'library_name', l.name,
        'paid_at', so.paid_at, 'amount', so.amount, 'plan_price', so.plan_price,
        'normal_plan_price', so.normal_plan_price, 'months', so.months, 'type', so.type) order by so.paid_at desc)
      from public.subscription_orders so left join public.libraries l on l.id = so.library_id
      where so.offer_id = p_offer and so.status = 'paid'), '[]'::jsonb));
end $$;
revoke all on function public.admin_offer_report(uuid) from public, anon;
grant execute on function public.admin_offer_report(uuid) to authenticated;
