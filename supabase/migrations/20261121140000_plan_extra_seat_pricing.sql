-- Subscription plan prices for "Base + extra seat" plans:
--   price = base price + extra seats x extra price per seat per month x months
--   e.g. Basic plan (50 seats incl., Rs 2 per extra seat / month), 70 seats, 3 months: 399 + 20 x 2 x 3 = 519.
-- The seat limit after paying is the included seats plus the extra seats bought.
-- A "seat limit" typed on a Base + extra seat plan that is not above its included seats only describes the included
-- seats, so it does not stop extra seats being bought.
-- The app sends the price it showed; the database prices the plan again and refuses the payment if they differ.

-- Highest seat count a Base + extra seat plan can be bought for (null = no limit).
create or replace function public.plan_extra_seat_cap(p public.subscription_plans) returns int
language sql immutable set search_path = '' as $$
  select case when p.max_seats is not null and p.max_seats > coalesce(p.included_seats, 0) then p.max_seats end $$;

create or replace function public.plan_price(p public.subscription_plans, months integer, seats integer)
returns numeric language plpgsql stable set search_path = '' as $$
declare
  k text := months::text;
  n int := greatest(coalesce(seats, 0), 1);
  slab jsonb;
  base numeric;
begin
  if p.pricing_type = 'fixed' then
    if p.max_seats is not null and n > p.max_seats then return null; end if;
    return (p.prices ->> k)::numeric;
  end if;
  if p.pricing_type = 'base_plus_seat' then
    if public.plan_extra_seat_cap(p) is not null and n > public.plan_extra_seat_cap(p) then return null; end if;
    base := (p.prices ->> k)::numeric;
    if base is null then return null; end if;
    return base + greatest(n - coalesce(p.included_seats, 0), 0)
      * coalesce((p.extra_seat_prices ->> k)::numeric, 0) * months;
  end if;
  for slab in select value from jsonb_array_elements(p.slabs) loop
    if n between (slab ->> 'min_seats')::int and (slab ->> 'max_seats')::int then
      return (slab -> 'prices' ->> k)::numeric;
    end if;
  end loop;
  return null;
end $$;

create or replace function public.plan_seat_limit(p public.subscription_plans, seats int) returns int
language plpgsql stable set search_path = '' as $$
declare
  n int := greatest(coalesce(seats, 0), 1);
  slab jsonb;
begin
  if p.pricing_type = 'fixed' then return p.max_seats; end if;
  if p.pricing_type = 'base_plus_seat' then
    -- included seats + extra seats bought
    return greatest(coalesce(p.included_seats, 0), n);
  end if;
  for slab in select value from jsonb_array_elements(p.slabs) loop
    if n between (slab ->> 'min_seats')::int and (slab ->> 'max_seats')::int then
      return (slab ->> 'max_seats')::int;
    end if;
  end loop;
  return null;
end $$;

-- p_expected_amount: the total the app showed. A different server price refuses the payment.
drop function public.prepare_platform_payment(uuid, uuid, integer, integer);
create function public.prepare_platform_payment(p_library uuid, p_plan uuid, p_months integer,
  p_seats integer default null, p_expected_amount numeric default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  plan public.subscription_plans;
  current_seats int;
  n int;
  price numeric;
  pay_id uuid;
begin
  if not public.is_library_owner(p_library) then
    raise exception 'Only the library owner can pay for the subscription.';
  end if;
  select * into plan from public.subscription_plans where id = p_plan and is_active;
  if plan.id is null then raise exception 'This plan is not available.'; end if;
  select count(*) into current_seats from public.seats where library_id = p_library and deleted_at is null;
  n := greatest(coalesce(p_seats, 0), current_seats);
  price := public.plan_price(plan, p_months, n);
  if price is null then raise exception 'This plan is not available for % seats and % months.', n, p_months; end if;
  if p_expected_amount is null or round(p_expected_amount, 2) <> round(price, 2) then
    raise exception 'PRICE_MISMATCH: The price has changed to Rs %. Please check the plan and try again.', price;
  end if;
  insert into public.platform_payments (library_id, plan_id, plan_name, months, seat_count, amount, source, created_by)
  values (p_library, plan.id, plan.name, p_months, n, price, 'razorpay', auth.uid())
  returning id into pay_id;
  return jsonb_build_object('payment_id', pay_id, 'amount', price, 'plan_name', plan.name, 'months', p_months,
    'seat_count', n, 'library_name', (select name from public.libraries where id = p_library),
    'phone', public.current_phone());
end $$;

revoke execute on function public.plan_extra_seat_cap(public.subscription_plans) from anon, public;
revoke execute on function public.prepare_platform_payment(uuid, uuid, integer, integer, numeric) from anon, public;
grant execute on function public.prepare_platform_payment(uuid, uuid, integer, integer, numeric) to authenticated;
