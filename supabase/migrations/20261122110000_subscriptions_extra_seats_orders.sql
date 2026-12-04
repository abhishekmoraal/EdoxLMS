-- Subscriptions v2: plans with included seats and an extra-seat fee, one subscription row per library, extra seats
-- priced for the days left, renewals, upgrades (next cycle or now), Razorpay orders, grace period, reminders,
-- the seat limit as a database trigger, and the scheduled jobs.

-- ==================================================================== Plans: included seats + extra-seat fee
alter table public.subscription_plans
  add column allow_extra_seats boolean not null default true,
  add column extra_seat_fee numeric(10, 2) not null default 0 check (extra_seat_fee >= 0),
  add column max_extra_seats integer check (max_extra_seats is null or max_extra_seats >= 0);

-- Existing plans move to the new model (old pricing columns are kept as they were, for history).
update public.subscription_plans set
  extra_seat_fee = coalesce((extra_seat_prices ->> '1')::numeric, 0),
  allow_extra_seats = true,
  max_extra_seats = case when max_seats > coalesce(included_seats, 0) then max_seats - coalesce(included_seats, 0) end
where pricing_type = 'base_plus_seat';
update public.subscription_plans set included_seats = coalesce(included_seats, max_seats, 0), allow_extra_seats = false
where pricing_type = 'fixed';
update public.subscription_plans p set
  included_seats = (select (s ->> 'max_seats')::int from jsonb_array_elements(p.slabs) s
                    order by (s ->> 'max_seats')::int desc limit 1),
  prices = case when p.prices = '{}'::jsonb
                then (select s -> 'prices' from jsonb_array_elements(p.slabs) s
                      order by (s ->> 'max_seats')::int desc limit 1)
                else p.prices end,
  allow_extra_seats = false
where pricing_type = 'slab';
update public.subscription_plans set pricing_type = 'base_plus_seat', included_seats = coalesce(included_seats, 0);
alter table public.subscription_plans alter column included_seats set default 0,
  alter column included_seats set not null;

create or replace function public.plan_period_price(p public.subscription_plans, months int) returns numeric
language sql immutable set search_path = '' as $$ select (p.prices ->> months::text)::numeric $$;

-- Months are added on the India calendar (31 Jan + 1 month = 28/29 Feb, India time).
create or replace function public.add_months_ist(t timestamptz, m int) returns timestamptz
language sql immutable set search_path = '' as $$
  select ((t at time zone 'Asia/Kolkata') + make_interval(months => m)) at time zone 'Asia/Kolkata' $$;

-- ==================================================================== One subscription row per library
create table public.library_subscriptions (
  library_id uuid primary key references public.libraries (id),
  plan_id uuid references public.subscription_plans (id) on delete set null,
  is_trial boolean not null default true,
  starts_at timestamptz not null default now(),
  ends_at timestamptz not null,
  included_seats integer check (included_seats is null or included_seats >= 0), -- the plan's, when bought
  extra_seats integer not null default 0 check (extra_seats >= 0),
  status text not null default 'trial' check (status in ('trial', 'active', 'grace', 'expired')),
  reminder_sent_for timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.library_subscriptions enable row level security;
revoke all on public.library_subscriptions from anon, authenticated;
grant select on public.library_subscriptions to authenticated;
create policy library_subscriptions_select on public.library_subscriptions for select to authenticated
  using (public.is_library_user(library_id) or public.is_platform_admin());

-- trial / active until the end; then grace for the days set by Administration (read-only, can pay); then expired.
create or replace function public.subscription_status(p_ends timestamptz, p_trial boolean) returns text
language sql stable security definer set search_path = '' as $$
  select case when p_ends > now() then case when p_trial then 'trial' else 'active' end
              when p_ends + make_interval(days => public.setting_int('grace_days', 3)) > now() then 'grace'
              else 'expired' end $$;

create or replace function public.prepare_library_subscription() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.status := public.subscription_status(new.ends_at, new.is_trial);
  new.updated_at := now();
  return new;
end $$;
create trigger library_subscriptions_prepare before insert or update on public.library_subscriptions
  for each row execute function public.prepare_library_subscription();

-- The library row keeps a copy (end date, plan, trial, seat limit) that the access checks read.
create or replace function public.copy_subscription_to_library() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  lim int := case when new.is_trial then null else coalesce(new.included_seats, 0) + new.extra_seats end;
begin
  update public.libraries set plan_id = new.plan_id, is_trial = new.is_trial, access_until = new.ends_at,
    seat_limit = lim
  where id = new.library_id
    and (plan_id, is_trial, access_until, seat_limit) is distinct from (new.plan_id, new.is_trial, new.ends_at, lim);
  return null;
end $$;
create trigger library_subscriptions_copy after insert or update on public.library_subscriptions
  for each row execute function public.copy_subscription_to_library();

insert into public.library_subscriptions (library_id, plan_id, is_trial, starts_at, ends_at, included_seats, extra_seats)
select l.id, l.plan_id, l.is_trial,
  coalesce((select h.start_date from public.subscription_history h where h.library_id = l.id
            order by h.created_at desc limit 1), l.created_at),
  l.access_until,
  case when l.is_trial then null else coalesce(p.included_seats, l.seat_limit, 0) end,
  case when l.is_trial then 0 else greatest(coalesce(l.seat_limit, 0) - coalesce(p.included_seats, l.seat_limit, 0), 0) end
from public.libraries l left join public.subscription_plans p on p.id = l.plan_id;

-- A new library starts its free trial (no seat limit).
create or replace function public.create_library_subscription() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.library_subscriptions (library_id, is_trial, starts_at, ends_at)
  values (new.id, true, new.created_at, new.access_until)
  on conflict (library_id) do nothing;
  return new;
end $$;
create trigger libraries_create_subscription after insert on public.libraries
  for each row execute function public.create_library_subscription();

-- ==================================================================== Seat limit in the database
-- Included + extra seats (no limit during the trial). Locks the subscription row, so two adds at the same time
-- cannot both pass.
create or replace function public.enforce_seat_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  sub public.library_subscriptions;
  lim int;
  used int;
begin
  if new.deleted_at is not null then return new; end if;
  if tg_op = 'UPDATE' and old.deleted_at is null then return new; end if; -- already counted
  select * into sub from public.library_subscriptions where library_id = new.library_id for update;
  if sub.library_id is null or sub.is_trial then return new; end if;
  lim := coalesce(sub.included_seats, 0) + sub.extra_seats;
  select count(*) into used from public.seats
  where library_id = new.library_id and deleted_at is null and id <> new.id;
  if used + 1 > lim then
    raise exception 'SEAT_LIMIT_REACHED: All % seats of your plan are in use. Buy extra seats or upgrade your plan.',
      lim;
  end if;
  return new;
end $$;
create trigger seats_enforce_limit before insert or update of deleted_at on public.seats
  for each row execute function public.enforce_seat_limit();

-- ==================================================================== Orders (was platform_payments)
alter table public.platform_payments rename to subscription_orders;
alter table public.subscription_orders rename column seat_count to seats;
alter policy platform_payments_select on public.subscription_orders rename to subscription_orders_select;
alter table public.subscription_orders
  add column type text,
  add column extra_seats integer not null default 0,
  add column days integer,
  add column platform text,
  add column razorpay_order_id text,
  add column failure_reason text,
  add column verified_at timestamptz,
  add column applied_at timestamptz,
  add column refund_id text,
  add column refunded_at timestamptz;
update public.subscription_orders set type = case when source = 'manual' then 'manual_extension' else 'renewal' end;
alter table public.subscription_orders alter column type set not null, alter column months drop not null;
alter table public.subscription_orders
  drop constraint platform_payments_months_check,
  drop constraint platform_payments_source_check,
  drop constraint platform_payments_status_check,
  add constraint subscription_orders_type_check check (type in ('new', 'renewal', 'extra_seats',
    'upgrade_next_cycle', 'upgrade_now', 'manual_extension')),
  add constraint subscription_orders_months_check check (months is null or months between 1 and 24),
  add constraint subscription_orders_source_check check (source in ('razorpay', 'manual', 'offline')),
  add constraint subscription_orders_status_check check (status in ('created', 'verified', 'paid', 'failed',
    'cancelled', 'refund_pending', 'refunded')),
  add constraint subscription_orders_platform_check check (platform is null or platform in ('android', 'ios', 'web'));
create unique index subscription_orders_razorpay_order on public.subscription_orders (razorpay_order_id)
  where razorpay_order_id is not null;
-- The same Razorpay payment is never applied twice.
create unique index subscription_orders_razorpay_payment on public.subscription_orders (razorpay_payment_id)
  where razorpay_payment_id is not null;
create index subscription_orders_library_idx on public.subscription_orders (library_id, created_at desc);

alter table public.subscription_history drop constraint subscription_history_type_check,
  add constraint subscription_history_type_check check (type in ('trial', 'paid', 'manual', 'extra_seats', 'upgrade'));

-- ==================================================================== Plan changes that start later
create table public.scheduled_plan_changes (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id),
  order_id uuid references public.subscription_orders (id),
  plan_id uuid not null references public.subscription_plans (id),
  months integer not null check (months between 1 and 24),
  included_seats integer not null,
  extra_seats integer not null default 0,
  effective_at timestamptz not null,
  status text not null default 'scheduled' check (status in ('scheduled', 'applied', 'cancelled')),
  created_at timestamptz not null default now(),
  applied_at timestamptz,
  cancelled_at timestamptz
);
create unique index scheduled_plan_changes_one on public.scheduled_plan_changes (library_id) where status = 'scheduled';
alter table public.scheduled_plan_changes enable row level security;
revoke all on public.scheduled_plan_changes from anon, authenticated;
grant select on public.scheduled_plan_changes to authenticated;
create policy scheduled_plan_changes_select on public.scheduled_plan_changes for select to authenticated
  using (public.is_library_owner(library_id) or public.is_platform_admin());

-- ==================================================================== Prices (server date, server values only)
-- p_type: new (after the trial), renewal, extra_seats, upgrade_next_cycle, upgrade_now.
create or replace function public.price_subscription(p_library uuid, p_type text, p_plan uuid default null,
  p_months int default null, p_seats int default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  sub public.library_subscriptions;
  cur public.subscription_plans;
  pl public.subscription_plans;
  used int;
  days_left int;
  extra int;
  base numeric;
  extra_amount numeric;
  starts timestamptz;
  ends timestamptz;
  scheduled boolean := false;
  forfeits boolean := false;
  has_change boolean;
begin
  select * into sub from public.library_subscriptions where library_id = p_library;
  if sub.library_id is null then raise exception 'Library not found.'; end if;
  if exists (select 1 from public.libraries where id = p_library and suspended_at is not null) then
    raise exception 'This library is suspended. Contact support.';
  end if;
  select * into cur from public.subscription_plans where id = sub.plan_id;
  select count(*) into used from public.seats where library_id = p_library and deleted_at is null;
  days_left := greatest(ceil(extract(epoch from (sub.ends_at - now())) / 86400.0), 0)::int;
  has_change := exists (select 1 from public.scheduled_plan_changes where library_id = p_library and status = 'scheduled');

  -- Extra seats: new seats x fee per seat per month x days left / 30, rounded up; they end with the plan.
  if p_type = 'extra_seats' then
    if sub.is_trial then raise exception 'Seats are not limited during the free trial.'; end if;
    if sub.ends_at <= now() then raise exception 'Your plan has ended. Renew it first, then add seats.'; end if;
    if cur.id is null or not cur.allow_extra_seats then
      raise exception 'Your plan does not allow extra seats. Upgrade to a bigger plan.';
    end if;
    if p_seats is null or p_seats not between 1 and 1000 then raise exception 'Choose how many seats to add.'; end if;
    if cur.max_extra_seats is not null and sub.extra_seats + p_seats > cur.max_extra_seats then
      raise exception 'Your plan allows at most % extra seats (you have %). Upgrade to a bigger plan.',
        cur.max_extra_seats, sub.extra_seats;
    end if;
    extra_amount := ceil(p_seats * cur.extra_seat_fee * days_left / 30.0);
    return jsonb_build_object('type', p_type, 'plan_id', cur.id, 'plan_name', cur.name, 'months', null,
      'days', days_left, 'seats', p_seats, 'extra_seats', p_seats, 'included_seats', sub.included_seats,
      'fee', cur.extra_seat_fee, 'plan_price', 0, 'extra_amount', extra_amount, 'amount', extra_amount,
      'starts_at', now(), 'ends_at', sub.ends_at, 'seats_in_use', used,
      'seat_limit', coalesce(sub.included_seats, 0) + sub.extra_seats + p_seats, 'scheduled', false, 'forfeits', false,
      'message', format('Your plan is valid until %s. Extra amount for %s seat%s: ₹%s.',
        to_char(sub.ends_at at time zone 'Asia/Kolkata', 'DD Mon YYYY'), p_seats,
        case when p_seats = 1 then '' else 's' end, extra_amount));
  end if;

  if p_type is null or p_type not in ('new', 'renewal', 'upgrade_next_cycle', 'upgrade_now') then
    raise exception 'Unknown payment type.';
  end if;
  if p_months is null or p_months not in (1, 3, 6, 12) then raise exception 'Choose 1, 3, 6 or 12 months.'; end if;
  select * into pl from public.subscription_plans
  where id = coalesce(p_plan, case when p_type = 'renewal' then sub.plan_id end) and is_active;
  if pl.id is null then raise exception 'This plan is not available. Choose another plan.'; end if;
  base := public.plan_period_price(pl, p_months);
  if base is null then raise exception '% is not sold for % months.', pl.name, p_months; end if;

  if p_type = 'new' then
    if not sub.is_trial then raise exception 'You already have a plan. Renew or upgrade it instead.'; end if;
    -- Bought during the free trial: the plan starts when the trial ends.
    scheduled := sub.ends_at > now();
    starts := greatest(now(), sub.ends_at);
  elsif p_type = 'renewal' then
    if sub.is_trial then raise exception 'Choose a plan first.'; end if;
    if pl.id is distinct from sub.plan_id then raise exception 'Renewal keeps your plan. Use Upgrade to change plan.'; end if;
    if has_change then raise exception 'A plan change is already scheduled for the next cycle.'; end if;
    starts := greatest(now(), sub.ends_at);
  elsif p_type = 'upgrade_next_cycle' then
    if sub.is_trial then raise exception 'Choose a plan first.'; end if;
    if sub.ends_at <= now() then raise exception 'Your plan has ended, so the new plan starts today: use Upgrade now.'; end if;
    if pl.id = sub.plan_id then raise exception 'This is your current plan. Use Renew.'; end if;
    if has_change then raise exception 'A plan change is already scheduled. Cancel it first.'; end if;
    scheduled := true;
    starts := sub.ends_at;
  else -- upgrade_now: starts today; the rest of the current plan is not carried forward
    if sub.is_trial then raise exception 'Choose a plan first.'; end if;
    if pl.id = sub.plan_id then raise exception 'This is your current plan. Use Renew.'; end if;
    if has_change then raise exception 'A plan change is already scheduled. Cancel it first.'; end if;
    starts := now();
    forfeits := sub.ends_at > now();
  end if;
  ends := public.add_months_ist(starts, p_months);

  -- Seats in use beyond the plan's included seats are paid as extra seats for the whole period.
  extra := greatest(used - pl.included_seats, 0);
  if extra > 0 and not pl.allow_extra_seats then
    raise exception 'Your library has % seats and % includes %. Choose a bigger plan.', used, pl.name, pl.included_seats;
  end if;
  if extra > 0 and pl.max_extra_seats is not null and extra > pl.max_extra_seats then
    raise exception 'Your library has % seats and % allows at most %. Choose a bigger plan.',
      used, pl.name, pl.included_seats + pl.max_extra_seats;
  end if;
  extra_amount := extra * pl.extra_seat_fee * p_months;
  return jsonb_build_object('type', p_type, 'plan_id', pl.id, 'plan_name', pl.name, 'months', p_months, 'days', null,
    'seats', used, 'extra_seats', extra, 'included_seats', pl.included_seats, 'fee', pl.extra_seat_fee,
    'plan_price', base, 'extra_amount', extra_amount, 'amount', base + extra_amount, 'starts_at', starts,
    'ends_at', ends, 'seats_in_use', used, 'seat_limit', pl.included_seats + extra, 'scheduled', scheduled,
    'forfeits', forfeits,
    'message', case when forfeits
      then 'Your current plan''s remaining amount will not be carried forward or adjusted.'
      when scheduled then format('%s starts on %s.', pl.name, to_char(starts at time zone 'Asia/Kolkata', 'DD Mon YYYY'))
      else format('%s is valid until %s.', pl.name, to_char(ends at time zone 'Asia/Kolkata', 'DD Mon YYYY')) end);
end $$;
revoke execute on function public.price_subscription(uuid, text, uuid, int, int) from public, anon, authenticated;

-- What the app shows before paying (owner or Administration).
create or replace function public.quote_subscription(p_library uuid, p_type text, p_plan uuid default null,
  p_months int default null, p_seats int default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not (public.is_library_owner(p_library) or public.is_platform_admin()) then
    raise exception 'Only the library owner can see prices.' using errcode = '42501';
  end if;
  return public.price_subscription(p_library, p_type, p_plan, p_months, p_seats);
end $$;
grant execute on function public.quote_subscription(uuid, text, uuid, int, int) to authenticated;

-- Creates the order with the server's price. Called by the create_order Edge Function as the signed-in owner.
create or replace function public.create_subscription_order(p_library uuid, p_type text, p_plan uuid default null,
  p_months int default null, p_seats int default null, p_platform text default 'web') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  q jsonb;
  mode text;
  order_id uuid;
begin
  if not public.is_library_owner(p_library) then
    raise exception 'Only the library owner can pay for the subscription.' using errcode = '42501';
  end if;
  if p_platform is null or p_platform not in ('android', 'ios', 'web') then raise exception 'Unknown platform.'; end if;
  mode := public.setting_text('payment_mode_' || p_platform, 'razorpay');
  if mode = 'off' then raise exception 'PAYMENTS_OFF: Online payments are turned off. Please contact EDOX support.'; end if;
  if mode = 'web' then raise exception 'PAY_ON_WEB: Please pay on the EDOX website.'; end if;
  q := public.price_subscription(p_library, p_type, p_plan, p_months, p_seats);
  insert into public.subscription_orders (library_id, plan_id, plan_name, type, months, seats, extra_seats, days, amount,
    status, source, platform, period_start, period_end, created_by)
  values (p_library, (q ->> 'plan_id')::uuid, q ->> 'plan_name', p_type, (q ->> 'months')::int, (q ->> 'seats')::int,
    (q ->> 'extra_seats')::int, (q ->> 'days')::int, (q ->> 'amount')::numeric, 'created', 'razorpay', p_platform,
    (q ->> 'starts_at')::timestamptz, (q ->> 'ends_at')::timestamptz, auth.uid())
  returning id into order_id;
  return q || jsonb_build_object('order_id', order_id, 'library_name',
    (select name from public.libraries where id = p_library), 'phone', public.current_phone());
end $$;
grant execute on function public.create_subscription_order(uuid, text, uuid, int, int, text) to authenticated;

-- ==================================================================== Applying a paid order (server only)
-- Called by the Razorpay webhook (payment.captured) and for offline / free orders. Idempotent: an order is applied
-- once, and a Razorpay payment id is used for one order only.
create or replace function public.apply_subscription_order(p_order uuid, p_payment_id text default null,
  p_amount_paise bigint default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o public.subscription_orders;
  sub public.library_subscriptions;
  pl public.subscription_plans;
  lib public.libraries;
  v_start timestamptz;
  v_end timestamptz;
  change_id uuid;
  later boolean;
  label text;
begin
  select * into o from public.subscription_orders where id = p_order for update;
  if o.id is null then raise exception 'Order not found.'; end if;
  if o.status = 'paid' then return jsonb_build_object('applied', false, 'reason', 'already_applied'); end if;
  if p_payment_id is not null and exists (
      select 1 from public.subscription_orders where razorpay_payment_id = p_payment_id and id <> o.id) then
    return jsonb_build_object('applied', false, 'reason', 'payment_used');
  end if;
  if p_amount_paise is not null and p_amount_paise <> round(o.amount * 100) then
    raise exception 'AMOUNT_MISMATCH: order % expects % paise, % paid.', o.id, round(o.amount * 100), p_amount_paise;
  end if;
  select * into sub from public.library_subscriptions where library_id = o.library_id for update;
  select * into lib from public.libraries where id = o.library_id;
  select * into pl from public.subscription_plans where id = o.plan_id;

  if o.type = 'extra_seats' then
    update public.library_subscriptions set extra_seats = extra_seats + o.seats
    where library_id = o.library_id returning * into sub;
    v_start := now();
    v_end := sub.ends_at;
    label := format('+%s seat%s', o.seats, case when o.seats = 1 then '' else 's' end);
  elsif o.type = 'manual_extension' then
    raise exception 'Manual extensions are applied by admin_extend_subscription.';
  else
    if pl.id is null then raise exception 'The plan of this order no longer exists.'; end if;
    later := o.type = 'upgrade_next_cycle' or (o.type = 'new' and sub.is_trial and sub.ends_at > now());
    if later then
      if exists (select 1 from public.scheduled_plan_changes where library_id = o.library_id and status = 'scheduled')
      then
        update public.subscription_orders set status = 'refund_pending', paid_at = now(),
          razorpay_payment_id = coalesce(p_payment_id, razorpay_payment_id),
          failure_reason = 'Another plan change was already scheduled.' where id = o.id;
        return jsonb_build_object('applied', false, 'reason', 'conflict');
      end if;
      v_start := greatest(sub.ends_at, now());
      v_end := public.add_months_ist(v_start, o.months);
      insert into public.scheduled_plan_changes (library_id, order_id, plan_id, months, included_seats, extra_seats,
        effective_at)
      values (o.library_id, o.id, pl.id, o.months, pl.included_seats, o.extra_seats, v_start)
      returning id into change_id;
    else
      v_start := case when o.type = 'renewal' then greatest(now(), sub.ends_at) else now() end;
      v_end := public.add_months_ist(v_start, o.months);
      update public.library_subscriptions set plan_id = pl.id, is_trial = false, ends_at = v_end,
        starts_at = case when o.type = 'renewal' and sub.ends_at > now() then starts_at else now() end,
        included_seats = pl.included_seats, extra_seats = o.extra_seats, reminder_sent_for = null
      where library_id = o.library_id returning * into sub;
    end if;
    label := public.duration_label(null, o.months);
  end if;

  update public.subscription_orders set status = 'paid', razorpay_payment_id = coalesce(p_payment_id, razorpay_payment_id),
    paid_at = coalesce(paid_at, now()), applied_at = now(), period_start = v_start,
    period_end = v_end, failure_reason = null
  where id = o.id;

  if change_id is null then
    insert into public.subscription_history (library_id, type, duration_label, start_date, end_date, amount, note,
      created_by, done_by)
    values (lib.id, case o.type when 'extra_seats' then 'extra_seats' when 'upgrade_now' then 'upgrade' else 'paid' end,
      label, v_start, v_end, o.amount,
      case when o.type = 'extra_seats' then 'Extra seats until the plan end date' else o.plan_name end, o.created_by,
      case o.source when 'razorpay' then 'Razorpay' when 'offline' then 'Offline payment' else 'Administration' end);
  end if;

  insert into public.notifications (user_id, library_id, kind, title, body)
  values (lib.owner_id, lib.id, 'system',
    case when change_id is not null then 'Plan change scheduled' when o.type = 'extra_seats' then 'Extra seats added'
         else 'Subscription active' end,
    case when change_id is not null
         then format('%s starts on %s.', pl.name, to_char(v_start at time zone 'Asia/Kolkata', 'DD Mon YYYY'))
         when o.type = 'extra_seats'
         then format('%s extra seat%s added. Seat limit %s until %s.', o.seats, case when o.seats = 1 then '' else 's' end,
              coalesce(sub.included_seats, 0) + sub.extra_seats, to_char(sub.ends_at at time zone 'Asia/Kolkata', 'DD Mon YYYY'))
         else format('%s is active until %s.', lib.name, to_char(v_end at time zone 'Asia/Kolkata', 'DD Mon YYYY'))
    end);

  return jsonb_build_object('applied', true, 'type', o.type, 'ends_at', sub.ends_at,
    'seat_limit', case when sub.is_trial then null else coalesce(sub.included_seats, 0) + sub.extra_seats end,
    'scheduled_at', case when change_id is not null then v_start end);
end $$;
revoke execute on function public.apply_subscription_order(uuid, text, bigint) from public, anon, authenticated;

create or replace function public.set_order_razorpay_order(p_order uuid, p_razorpay_order text) returns void
language sql security definer set search_path = '' as $$
  update public.subscription_orders set razorpay_order_id = p_razorpay_order where id = p_order $$;

-- The app's checkout returned a valid signature: shown as "confirming" until the webhook applies it.
create or replace function public.mark_order_verified(p_order uuid, p_payment_id text) returns void
language sql security definer set search_path = '' as $$
  update public.subscription_orders set status = 'verified', verified_at = now(),
    razorpay_payment_id = coalesce(razorpay_payment_id, p_payment_id)
  where id = p_order and status in ('created', 'failed')
    and not exists (select 1 from public.subscription_orders o2 where o2.razorpay_payment_id = p_payment_id
                    and o2.id <> p_order) $$;

-- A failed attempt changes nothing (a later attempt on the same order can still succeed).
create or replace function public.fail_subscription_order(p_order uuid, p_reason text) returns void
language sql security definer set search_path = '' as $$
  update public.subscription_orders set status = 'failed', failure_reason = left(p_reason, 300)
  where id = p_order and status in ('created', 'verified') $$;

create or replace function public.mark_order_refunded(p_order uuid, p_refund_id text) returns void
language sql security definer set search_path = '' as $$
  update public.subscription_orders set status = 'refunded', refund_id = p_refund_id, refunded_at = now()
  where id = p_order and status = 'refund_pending' $$;

revoke execute on function public.set_order_razorpay_order(uuid, text) from public, anon, authenticated;
revoke execute on function public.mark_order_verified(uuid, text) from public, anon, authenticated;
revoke execute on function public.fail_subscription_order(uuid, text) from public, anon, authenticated;
revoke execute on function public.mark_order_refunded(uuid, text) from public, anon, authenticated;

-- Owner cancels a scheduled plan change before it starts; a paid one is refunded in full by the Edge Function.
create or replace function public.cancel_scheduled_plan_change(p_change uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c public.scheduled_plan_changes;
  o public.subscription_orders;
begin
  select * into c from public.scheduled_plan_changes where id = p_change for update;
  if c.id is null or c.status <> 'scheduled' then raise exception 'There is no scheduled plan change to cancel.'; end if;
  if not (public.is_library_owner(c.library_id) or public.has_admin_permission('payments')) then
    raise exception 'Only the library owner can cancel the plan change.' using errcode = '42501';
  end if;
  update public.scheduled_plan_changes set status = 'cancelled', cancelled_at = now() where id = c.id;
  update public.subscription_orders set status = 'refund_pending'
  where id = c.order_id and status = 'paid' and amount > 0 and razorpay_payment_id is not null
  returning * into o;
  if public.is_platform_admin() and not public.is_library_owner(c.library_id) then
    perform public.log_admin_action('plan_change_cancelled', c.library_id, jsonb_build_object('change', c.id));
  end if;
  return jsonb_build_object('cancelled', true, 'refund', o.id is not null, 'order_id', o.id,
    'razorpay_payment_id', o.razorpay_payment_id, 'amount', o.amount);
end $$;
grant execute on function public.cancel_scheduled_plan_change(uuid) to authenticated;

-- ==================================================================== Scheduled jobs (every 5 minutes)
create or replace function public.run_subscription_jobs() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  c record;
  s record;
  activated int := 0;
  reminded int := 0;
  graced int := 0;
  remind_days int := public.setting_int('plan_reminder_days', 7);
  grace_days int := public.setting_int('grace_days', 3);
  ends timestamptz;
begin
  -- 1. Scheduled upgrades (and plans bought during the trial) start on their date.
  for c in select * from public.scheduled_plan_changes where status = 'scheduled' and effective_at <= now()
           for update skip locked loop
    ends := public.add_months_ist(c.effective_at, c.months);
    update public.library_subscriptions set plan_id = c.plan_id, is_trial = false, starts_at = c.effective_at,
      ends_at = ends, included_seats = c.included_seats, extra_seats = c.extra_seats, reminder_sent_for = null
    where library_id = c.library_id;
    update public.scheduled_plan_changes set status = 'applied', applied_at = now() where id = c.id;
    insert into public.subscription_history (library_id, type, duration_label, start_date, end_date, amount, note, done_by)
    select c.library_id, 'upgrade', public.duration_label(null, c.months), c.effective_at, ends,
      coalesce(o.amount, 0), p.name, 'Razorpay'
    from public.subscription_plans p left join public.subscription_orders o on o.id = c.order_id where p.id = c.plan_id;
    insert into public.notifications (user_id, library_id, kind, title, body)
    select l.owner_id, l.id, 'system', 'New plan active',
      format('%s is active until %s.', p.name, to_char(ends at time zone 'Asia/Kolkata', 'DD Mon YYYY'))
    from public.libraries l, public.subscription_plans p where l.id = c.library_id and p.id = c.plan_id;
    activated := activated + 1;
  end loop;

  -- 2. active / trial -> grace -> expired.
  for s in select ls.*, l.owner_id, l.name from public.library_subscriptions ls join public.libraries l on l.id = ls.library_id
           where ls.status is distinct from public.subscription_status(ls.ends_at, ls.is_trial) loop
    update public.library_subscriptions set updated_at = now() where library_id = s.library_id; -- status recomputed
    if public.subscription_status(s.ends_at, s.is_trial) = 'grace' then
      insert into public.notifications (user_id, library_id, kind, title, body)
      values (s.owner_id, s.library_id, 'system', case when s.is_trial then 'Free trial ended' else 'Plan ended' end,
        format('%s is read-only now. Pay within %s day%s to keep using it.', s.name, grace_days,
          case when grace_days = 1 then '' else 's' end));
      graced := graced + 1;
    end if;
  end loop;

  -- 3. Reminder N days before the plan or trial ends (once per end date; not when a new plan is already scheduled).
  for s in select ls.*, l.owner_id, l.name from public.library_subscriptions ls join public.libraries l on l.id = ls.library_id
           where ls.ends_at > now() and ls.ends_at <= now() + make_interval(days => remind_days)
             and ls.reminder_sent_for is distinct from ls.ends_at and l.suspended_at is null
             and not exists (select 1 from public.scheduled_plan_changes c2
                             where c2.library_id = ls.library_id and c2.status = 'scheduled') loop
    insert into public.notifications (user_id, library_id, kind, title, body)
    values (s.owner_id, s.library_id, 'system', case when s.is_trial then 'Free trial ends soon' else 'Plan ends soon' end,
      format('%s %s on %s. Renew to keep using it without a break.', s.name,
        case when s.is_trial then 'free trial ends' else 'plan ends' end,
        to_char(s.ends_at at time zone 'Asia/Kolkata', 'DD Mon YYYY')));
    update public.library_subscriptions set reminder_sent_for = s.ends_at where library_id = s.library_id;
    reminded := reminded + 1;
  end loop;
  return jsonb_build_object('activated', activated, 'grace', graced, 'reminded', reminded);
end $$;
revoke execute on function public.run_subscription_jobs() from public, anon, authenticated;

-- Daily clean-up (old notifications, abandoned orders). Seats in the Bin follow the Bin retention setting.
create or replace function public.purge_old_records() returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.notifications where created_at < now() - interval '3 months';
  update public.subscription_orders set status = 'cancelled'
  where status = 'created' and created_at < now() - interval '2 days';
  delete from public.web_handoff_tokens where created_at < now() - interval '1 day';
end $$;

select cron.schedule('edox-subscriptions', '*/5 * * * *', 'select public.run_subscription_jobs()');
select cron.schedule('edox-data-retention', '45 20 * * *', 'select public.apply_data_retention()');

-- ==================================================================== Administration
-- Manual extension: the plan AND its extra seats run to the new end date. Recorded as a free order.
drop function if exists public.admin_extend_subscription(uuid, integer, integer, date, text);
create function public.admin_extend_subscription(p_library uuid, p_days integer default null,
  p_months integer default null, p_end_date date default null, p_note text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  sub public.library_subscriptions;
  lib public.libraries;
  start_at timestamptz;
  end_at timestamptz;
  label text;
begin
  perform public.require_admin_permission('payments');
  if (p_days is not null)::int + (p_months is not null)::int + (p_end_date is not null)::int <> 1 then
    raise exception 'Choose how long to extend.';
  end if;
  select * into sub from public.library_subscriptions where library_id = p_library for update;
  select * into lib from public.libraries where id = p_library;
  if sub.library_id is null then raise exception 'Library not found.'; end if;
  start_at := greatest(now(), sub.ends_at);
  if p_days is not null then
    if p_days not between 1 and 3650 then raise exception 'Extend by 1 day or more.'; end if;
    end_at := start_at + make_interval(days => p_days);
    label := public.duration_label(p_days, null);
  elsif p_months is not null then
    if p_months not between 1 and 120 then raise exception 'Extend by 1 month or more.'; end if;
    end_at := public.add_months_ist(start_at, p_months);
    label := public.duration_label(null, p_months);
  else
    end_at := ((p_end_date + 1)::timestamp at time zone 'Asia/Kolkata') - interval '1 second';
    if end_at <= start_at then
      raise exception 'Choose a new end date after %.', to_char(start_at at time zone 'Asia/Kolkata', 'DD-MM-YYYY');
    end if;
    label := public.duration_label(p_end_date - (start_at at time zone 'Asia/Kolkata')::date, null);
  end if;

  update public.library_subscriptions set ends_at = end_at, reminder_sent_for = null where library_id = p_library;
  -- A plan change waiting for the end date moves with it.
  update public.scheduled_plan_changes set effective_at = end_at where library_id = p_library and status = 'scheduled';
  insert into public.subscription_orders (library_id, plan_id, plan_name, type, months, days, amount, status, source,
    period_start, period_end, paid_at, applied_at, note, created_by)
  values (p_library, sub.plan_id, (select name from public.subscription_plans where id = sub.plan_id),
    'manual_extension', p_months, p_days, 0, 'paid', 'manual', start_at, end_at, now(), now(),
    nullif(trim(p_note), ''), auth.uid());
  insert into public.subscription_history (library_id, type, duration_label, start_date, end_date, amount, note,
    created_by, done_by)
  values (p_library, 'manual', label, start_at, end_at, 0, nullif(trim(p_note), ''), auth.uid(), public.admin_display_name());
  insert into public.notifications (user_id, library_id, kind, title, body)
  values (lib.owner_id, lib.id, 'system', 'Subscription extended',
    format('Your subscription has been extended till %s.', to_char(end_at at time zone 'Asia/Kolkata', 'DD-MM-YYYY')));
  return jsonb_build_object('start_date', start_at, 'end_date', end_at, 'duration_label', label);
end $$;
grant execute on function public.admin_extend_subscription(uuid, integer, integer, date, text) to authenticated;

-- Extra seats given without payment (until the plan end date).
create or replace function public.admin_add_extra_seats(p_library uuid, p_seats int, p_note text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  sub public.library_subscriptions;
  order_id uuid;
begin
  perform public.require_admin_permission('payments');
  if p_seats is null or p_seats not between 1 and 1000 then raise exception 'Enter 1 to 1000 seats.'; end if;
  select * into sub from public.library_subscriptions where library_id = p_library for update;
  if sub.library_id is null then raise exception 'Library not found.'; end if;
  if sub.is_trial then raise exception 'Seats are not limited during the free trial.'; end if;
  insert into public.subscription_orders (library_id, plan_id, plan_name, type, seats, amount, status, source, note,
    created_by)
  values (p_library, sub.plan_id, (select name from public.subscription_plans where id = sub.plan_id), 'extra_seats',
    p_seats, 0, 'created', 'manual', nullif(trim(p_note), ''), auth.uid())
  returning id into order_id;
  perform public.apply_subscription_order(order_id);
  perform public.log_admin_action('extra_seats_added', p_library, jsonb_build_object('seats', p_seats, 'note', p_note),
    jsonb_build_object('extra_seats', sub.extra_seats), jsonb_build_object('extra_seats', sub.extra_seats + p_seats));
  return jsonb_build_object('extra_seats', sub.extra_seats + p_seats);
end $$;
grant execute on function public.admin_add_extra_seats(uuid, int, text) to authenticated;

-- A payment received outside Razorpay (cash, bank transfer): priced like the app, amount as received.
create or replace function public.admin_record_offline_payment(p_library uuid, p_type text, p_plan uuid default null,
  p_months int default null, p_seats int default null, p_amount numeric default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  q jsonb;
  order_id uuid;
  result jsonb;
begin
  perform public.require_admin_permission('payments');
  q := public.price_subscription(p_library, p_type, p_plan, p_months, p_seats);
  if p_amount is not null and p_amount < 0 then raise exception 'Enter the amount received.'; end if;
  insert into public.subscription_orders (library_id, plan_id, plan_name, type, months, seats, extra_seats, days, amount,
    status, source, note, created_by)
  values (p_library, (q ->> 'plan_id')::uuid, q ->> 'plan_name', p_type, (q ->> 'months')::int, (q ->> 'seats')::int,
    (q ->> 'extra_seats')::int, (q ->> 'days')::int, coalesce(p_amount, (q ->> 'amount')::numeric), 'created', 'offline',
    nullif(trim(p_note), ''), auth.uid())
  returning id into order_id;
  result := public.apply_subscription_order(order_id);
  perform public.log_admin_action('offline_payment_recorded', p_library, jsonb_build_object('type', p_type,
    'plan', q ->> 'plan_name', 'amount', coalesce(p_amount, (q ->> 'amount')::numeric), 'note', p_note), null, result);
  return result || jsonb_build_object('order_id', order_id);
end $$;
grant execute on function public.admin_record_offline_payment(uuid, text, uuid, int, int, numeric, text) to authenticated;

-- Plan and extra seats set by Administration (no payment; the end date does not change).
drop function if exists public.admin_set_library_plan(uuid, uuid, integer);
create function public.admin_set_library_plan(p_library uuid, p_plan uuid, p_extra_seats int) returns void
language plpgsql security definer set search_path = '' as $$
declare
  sub public.library_subscriptions;
  pl public.subscription_plans;
begin
  perform public.require_admin_permission('libraries');
  select * into sub from public.library_subscriptions where library_id = p_library for update;
  if sub.library_id is null then raise exception 'Library not found.'; end if;
  if p_extra_seats is not null and p_extra_seats not between 0 and 10000 then raise exception 'Enter 0 or more extra seats.'; end if;
  if p_plan is not null then
    select * into pl from public.subscription_plans where id = p_plan;
    if pl.id is null then raise exception 'Plan not found.'; end if;
  end if;
  update public.library_subscriptions set
    plan_id = coalesce(pl.id, plan_id),
    is_trial = case when pl.id is not null then false else is_trial end,
    included_seats = coalesce(pl.included_seats, included_seats),
    extra_seats = coalesce(p_extra_seats, extra_seats)
  where library_id = p_library;
  perform public.log_admin_action('plan_changed', p_library,
    jsonb_build_object('plan', coalesce(pl.name, (select name from public.subscription_plans where id = sub.plan_id)),
      'extra_seats', coalesce(p_extra_seats, sub.extra_seats)),
    jsonb_build_object('plan_id', sub.plan_id, 'is_trial', sub.is_trial, 'included_seats', sub.included_seats,
      'extra_seats', sub.extra_seats),
    (select jsonb_build_object('plan_id', plan_id, 'is_trial', is_trial, 'included_seats', included_seats,
      'extra_seats', extra_seats) from public.library_subscriptions where library_id = p_library));
  insert into public.notifications (user_id, library_id, kind, title, body)
  select owner_id, id, 'system', 'Plan updated', 'EDOX Administration updated your plan and seats.'
  from public.libraries where id = p_library;
end $$;
grant execute on function public.admin_set_library_plan(uuid, uuid, int) to authenticated;

-- The libraries list shows the subscription details.
drop function public.admin_libraries();
create function public.admin_libraries()
returns table (id uuid, name text, address text, location text, owner_name text, owner_phone text, plan_name text,
  plan_id uuid, is_trial boolean, access_until timestamptz, seat_limit integer, seat_count bigint,
  member_count bigint, created_at timestamptz, suspended_at timestamptz, suspended_reason text, admin_note text,
  included_seats integer, extra_seats integer, status text, scheduled_plan text, scheduled_at timestamptz,
  starts_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  return query
    select l.id, l.name, l.address, l.location, p.full_name, p.phone, sp.name, l.plan_id, l.is_trial, l.access_until,
           l.seat_limit,
           (select count(*) from public.seats s where s.library_id = l.id and s.deleted_at is null),
           (select count(*) from public.members m where m.library_id = l.id and m.deleted_at is null),
           l.created_at, l.suspended_at, l.suspended_reason, l.admin_note,
           ls.included_seats, ls.extra_seats, public.subscription_status(ls.ends_at, ls.is_trial),
           (select p2.name from public.scheduled_plan_changes c join public.subscription_plans p2 on p2.id = c.plan_id
            where c.library_id = l.id and c.status = 'scheduled'),
           (select c.effective_at from public.scheduled_plan_changes c where c.library_id = l.id and c.status = 'scheduled'),
           ls.starts_at
    from public.libraries l
    join public.profiles p on p.id = l.owner_id
    left join public.library_subscriptions ls on ls.library_id = l.id
    left join public.subscription_plans sp on sp.id = l.plan_id
    order by l.created_at desc;
end $$;
revoke execute on function public.admin_libraries() from public, anon;
grant execute on function public.admin_libraries() to authenticated;

-- Dashboard and revenue read the orders table (Razorpay and offline payments count as revenue).
do $$
declare
  f text;
  def text;
begin
  foreach f in array array['admin_dashboard', 'admin_revenue_report'] loop
    select pg_get_functiondef(p.oid) into def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = f;
    def := replace(def, 'public.platform_payments', 'public.subscription_orders');
    def := replace(def, 'p.source = ''razorpay''', 'p.source in (''razorpay'', ''offline'')');
    def := replace(def, 'source = ''razorpay''', 'source in (''razorpay'', ''offline'')');
    execute def;
  end loop;
end $$;

-- ==================================================================== Old payment-link functions
drop function if exists public.apply_platform_payment(uuid, text);
drop function if exists public.prepare_platform_payment(uuid, uuid, integer, integer, numeric);
drop function if exists public.admin_extend_library(uuid, integer, text);
