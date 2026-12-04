-- Administration: free trial length for new libraries (app_settings "free_trial_days"), manual extension by days,
-- months or an exact end date, and a subscription history (trial, Razorpay payments, manual extensions).
-- Only platform admins can change the trial days or extend (403 otherwise). Owners read only their own history.

insert into public.app_settings (key, value) values ('free_trial_days', '30') on conflict (key) do nothing;

-- -------------------------------------------------------------------- History
create table public.subscription_history (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id),
  type text not null check (type in ('trial', 'paid', 'manual')),
  duration_label text,
  start_date timestamptz not null,
  end_date timestamptz not null,
  amount numeric(10, 2) not null default 0,
  note text,
  created_by uuid references public.profiles (id) on delete set null,
  -- "Done by": the admin's name, "Razorpay", or empty for the trial.
  done_by text,
  created_at timestamptz not null default now()
);
create index subscription_history_library_idx on public.subscription_history (library_id, created_at desc);

alter table public.subscription_history enable row level security;
create policy subscription_history_select on public.subscription_history for select to authenticated
  using (public.is_library_owner(library_id) or public.is_platform_admin());
revoke all on public.subscription_history from anon;
revoke insert, update, delete on public.subscription_history from authenticated;

-- "+15 days", "+1 month", "+3 months", "+1 year"
create or replace function public.duration_label(p_days int, p_months int) returns text
language sql immutable set search_path = '' as $$
  select case
    when p_months is not null and p_months % 12 = 0 then
      '+' || (p_months / 12) || case when p_months = 12 then ' year' else ' years' end
    when p_months is not null then '+' || p_months || case when p_months = 1 then ' month' else ' months' end
    else '+' || coalesce(p_days, 0) || case when p_days = 1 then ' day' else ' days' end
  end $$;

-- -------------------------------------------------------------------- Free trial
-- New libraries: trial from now to now + free_trial_days, read on the server when the library is created.
create or replace function public.set_library_trial() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  days int := greatest(coalesce((select value from public.app_settings where key = 'free_trial_days')::int, 30), 0);
begin
  new.is_trial := true;
  new.created_at := coalesce(new.created_at, now());
  new.access_until := new.created_at + make_interval(days => days);
  return new;
end $$;

create or replace function public.record_library_trial() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.subscription_history (library_id, type, duration_label, start_date, end_date, amount)
  values (new.id, 'trial', public.duration_label((new.access_until::date - new.created_at::date), null),
    new.created_at, new.access_until, 0);
  return new;
end $$;

create trigger libraries_set_trial before insert on public.libraries
  for each row execute function public.set_library_trial();
create trigger libraries_record_trial after insert on public.libraries
  for each row execute function public.record_library_trial();

-- Administration > Settings: trial days for libraries created from now on (existing trials stay the same).
create or replace function public.admin_set_trial_days(p_days int) returns int
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then
    raise exception 'Only Administration can change the free trial.' using errcode = '42501';
  end if;
  if p_days is null or p_days < 0 or p_days > 3650 then raise exception 'Enter 0 or more days.'; end if;
  insert into public.app_settings (key, value, updated_at) values ('free_trial_days', p_days::text, now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  return p_days;
end $$;

-- -------------------------------------------------------------------- Payments (Razorpay and old manual) -> history
create or replace function public.apply_platform_payment(p_payment uuid, p_razorpay_payment_id text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  pay public.platform_payments;
  lib public.libraries;
  plan public.subscription_plans;
  start_at timestamptz;
  end_at timestamptz;
begin
  select * into pay from public.platform_payments where id = p_payment for update;
  if pay.id is null then raise exception 'Payment not found.'; end if;
  if pay.status = 'paid' then return; end if;
  select * into lib from public.libraries where id = pay.library_id for update;
  select * into plan from public.subscription_plans where id = pay.plan_id;
  start_at := greatest(now(), lib.access_until);
  end_at := start_at + make_interval(months => pay.months);
  update public.platform_payments set status = 'paid', razorpay_payment_id = coalesce(p_razorpay_payment_id,
    razorpay_payment_id), paid_at = now(), period_start = start_at, period_end = end_at where id = pay.id;
  update public.libraries set access_until = end_at,
    is_trial = case when pay.source = 'razorpay' then false else is_trial end,
    plan_id = coalesce(plan.id, plan_id),
    seat_limit = case when plan.id is not null then public.plan_seat_limit(plan, pay.seat_count) else seat_limit end
  where id = lib.id;
  insert into public.subscription_history (library_id, type, duration_label, start_date, end_date, amount, note,
    created_by, done_by)
  values (lib.id, case when pay.source = 'razorpay' then 'paid' else 'manual' end,
    public.duration_label(null, pay.months), start_at, end_at,
    case when pay.source = 'razorpay' then pay.amount else 0 end, pay.note, pay.created_by,
    case when pay.source = 'razorpay' then 'Razorpay'
         else coalesce((select full_name from public.profiles where id = pay.created_by), 'Administration') end);
  insert into public.notifications (user_id, library_id, kind, title, body)
  values (lib.owner_id, lib.id, 'system', 'Subscription extended',
    case when pay.source = 'razorpay'
         then format('%s is active until %s.', lib.name, to_char(end_at at time zone 'Asia/Kolkata', 'DD Mon YYYY'))
         else format('Your subscription has been extended till %s.',
                     to_char(end_at at time zone 'Asia/Kolkata', 'DD-MM-YYYY')) end);
end $$;

-- -------------------------------------------------------------------- Manual extension
-- Active: the time is added to the current end date. Expired: it starts from now.
-- Give exactly one of: p_days, p_months, or p_end_date (a new end date, India date; access lasts to the end of it).
create or replace function public.admin_extend_subscription(p_library uuid, p_days int default null,
  p_months int default null, p_end_date date default null, p_note text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  lib public.libraries;
  start_at timestamptz;
  end_at timestamptz;
  label text;
  admin_name text;
begin
  if not public.is_platform_admin() then
    raise exception 'Only Administration can extend a subscription.' using errcode = '42501';
  end if;
  if (p_days is not null)::int + (p_months is not null)::int + (p_end_date is not null)::int <> 1 then
    raise exception 'Choose how long to extend.';
  end if;
  select * into lib from public.libraries where id = p_library for update;
  if lib.id is null then raise exception 'Library not found.'; end if;
  start_at := greatest(now(), lib.access_until);

  if p_days is not null then
    if p_days not between 1 and 3650 then raise exception 'Extend by 1 day or more.'; end if;
    end_at := start_at + make_interval(days => p_days);
    label := public.duration_label(p_days, null);
  elsif p_months is not null then
    if p_months not between 1 and 120 then raise exception 'Extend by 1 month or more.'; end if;
    end_at := start_at + make_interval(months => p_months);
    label := public.duration_label(null, p_months);
  else
    end_at := ((p_end_date + 1)::timestamp at time zone 'Asia/Kolkata') - interval '1 second';
    if end_at <= start_at then
      raise exception 'Choose a new end date after %.', to_char(start_at at time zone 'Asia/Kolkata', 'DD-MM-YYYY');
    end if;
    label := public.duration_label(p_end_date - (start_at at time zone 'Asia/Kolkata')::date, null);
  end if;

  update public.libraries set access_until = end_at where id = lib.id;
  admin_name := coalesce((select nullif(trim(full_name), '') from public.profiles where id = auth.uid()),
                         'Administration');
  insert into public.subscription_history (library_id, type, duration_label, start_date, end_date, amount, note,
    created_by, done_by)
  values (lib.id, 'manual', label, start_at, end_at, 0, nullif(trim(p_note), ''), auth.uid(), admin_name);
  insert into public.notifications (user_id, library_id, kind, title, body)
  values (lib.owner_id, lib.id, 'system', 'Subscription extended',
    format('Your subscription has been extended till %s.', to_char(end_at at time zone 'Asia/Kolkata', 'DD-MM-YYYY')));
  return jsonb_build_object('start_date', start_at, 'end_date', end_at, 'duration_label', label);
end $$;

-- -------------------------------------------------------------------- Earlier history
-- Trials of existing libraries (they had the old 1-month default) and their paid / manual payments.
insert into public.subscription_history (library_id, type, duration_label, start_date, end_date, amount, created_at)
select l.id, 'trial', '+1 month', l.created_at, l.created_at + interval '1 month', 0, l.created_at
from public.libraries l;

insert into public.subscription_history (library_id, type, duration_label, start_date, end_date, amount, note,
  created_by, done_by, created_at)
select p.library_id, case when p.source = 'razorpay' then 'paid' else 'manual' end,
  public.duration_label(null, p.months), p.period_start, p.period_end,
  case when p.source = 'razorpay' then p.amount else 0 end, p.note, p.created_by,
  case when p.source = 'razorpay' then 'Razorpay'
       else coalesce((select full_name from public.profiles where id = p.created_by), 'Administration') end,
  coalesce(p.paid_at, p.created_at)
from public.platform_payments p
where p.status = 'paid' and p.period_start is not null and p.period_end is not null;

revoke execute on function public.set_library_trial() from anon, public, authenticated;
revoke execute on function public.record_library_trial() from anon, public, authenticated;
revoke execute on function public.duration_label(int, int) from anon, public;
revoke execute on function public.admin_set_trial_days(int) from anon, public;
revoke execute on function public.admin_extend_subscription(uuid, int, int, date, text) from anon, public;
grant execute on function public.admin_set_trial_days(int) to authenticated;
grant execute on function public.admin_extend_subscription(uuid, int, int, date, text) to authenticated;
