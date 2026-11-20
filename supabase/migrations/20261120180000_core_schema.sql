-- EDOX Library: core tables.
-- Phone numbers are stored the way Supabase Auth stores them: country code + number, no "+" (e.g. 919876543210).
-- Member mobiles are stored as the 10-digit Indian number.

-- -------------------------------------------------------------------- Profiles
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  phone text unique,
  full_name text,
  created_at timestamptz not null default now()
);

create or replace function public.handle_auth_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, phone) values (new.id, new.phone)
  on conflict (id) do update set phone = excluded.phone;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_auth_user();
create trigger on_auth_user_phone_changed after update of phone on auth.users
  for each row execute function public.handle_auth_user();

-- Mobile numbers allowed into the Administration app. Edited only from the Supabase dashboard.
create table public.platform_admins (
  phone text primary key check (phone ~ '^[0-9]{10,15}$'),
  name text,
  created_at timestamptz not null default now()
);

-- -------------------------------------------------------------------- Subscription plans (Administration)
create table public.subscription_plans (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 2 and 60),
  description text,
  pricing_type text not null check (pricing_type in ('fixed', 'base_plus_seat', 'slab')),
  -- Price per duration, keyed by months: {"1": 499, "3": 1399, "6": 2599, "12": 4999}.
  -- fixed: the price. base_plus_seat: the base price that includes `included_seats`.
  prices jsonb not null default '{}'::jsonb,
  included_seats int check (included_seats is null or included_seats >= 0),
  -- base_plus_seat: price of each extra seat, per duration (same keys as prices).
  extra_seat_prices jsonb not null default '{}'::jsonb,
  -- slab: [{"min_seats": 1, "max_seats": 100, "prices": {"1": 299, "12": 2999}}, ...]
  slabs jsonb not null default '[]'::jsonb,
  -- Seat limit for fixed / base_plus_seat plans (null = no limit). Slab plans use the slab's max_seats.
  max_seats int check (max_seats is null or max_seats > 0),
  is_active boolean not null default true,
  sort_order int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- -------------------------------------------------------------------- Libraries
create table public.libraries (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles (id) on delete cascade,
  name text not null check (length(trim(name)) between 2 and 100),
  address text not null check (length(trim(address)) between 5 and 300),
  location text,
  latitude double precision,
  longitude double precision,
  is_trial boolean not null default true,
  access_until timestamptz not null default (now() + interval '1 month'),
  plan_id uuid references public.subscription_plans (id) on delete set null,
  seat_limit int check (seat_limit is null or seat_limit > 0), -- null = no limit (trial)
  reminder_days_before int not null default 3 check (reminder_days_before between 1 and 30),
  created_at timestamptz not null default now()
);
create index libraries_owner_idx on public.libraries (owner_id);

-- Staff logins: added by mobile number, linked when that number signs in.
create table public.library_staff (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  phone text not null check (phone ~ '^91[6-9][0-9]{9}$'),
  name text not null check (length(trim(name)) between 1 and 80),
  can_add_members boolean not null default false,
  can_edit_members boolean not null default false,
  can_collect_fees boolean not null default false,
  can_edit_fees boolean not null default false,
  can_assign_seats boolean not null default false,
  can_send_announcements boolean not null default false,
  can_manage_expenses boolean not null default false,
  can_view_insights boolean not null default false,
  created_at timestamptz not null default now(),
  unique (library_id, phone)
);
create index library_staff_phone_idx on public.library_staff (phone);

-- -------------------------------------------------------------------- Slots, seats, lockers
create table public.slots (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 40),
  start_time time not null,
  end_time time not null check (end_time <> start_time),
  default_fee numeric(10, 2) not null check (default_fee >= 0), -- per month
  created_at timestamptz not null default now()
);
create index slots_library_idx on public.slots (library_id);

create table public.seats (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  series text not null check (series ~ '^[A-Z]{1,3}$'),
  number int not null check (number between 1 and 9999),
  label text generated always as (series || number::text) stored,
  under_maintenance boolean not null default false,
  created_at timestamptz not null default now(),
  deleted_at timestamptz
);
create unique index seats_label_unique on public.seats (library_id, label) where deleted_at is null;
create index seats_library_idx on public.seats (library_id);

create table public.lockers (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  label text not null check (length(trim(label)) between 1 and 20),
  created_at timestamptz not null default now(),
  unique (library_id, label)
);

-- -------------------------------------------------------------------- Members, payments, history
create table public.members (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  full_name text not null check (length(trim(full_name)) between 1 and 100),
  mobile text not null check (mobile ~ '^[6-9][0-9]{9}$'),
  gender text not null check (gender in ('male', 'female', 'other')),
  alt_mobile text check (alt_mobile is null or alt_mobile ~ '^[6-9][0-9]{9}$'),
  email text check (email is null or email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  address text,
  aadhaar text check (aadhaar is null or aadhaar ~ '^[2-9][0-9]{11}$'),
  slot_id uuid references public.slots (id) on delete restrict,
  seat_id uuid references public.seats (id) on delete set null,
  locker_id uuid references public.lockers (id) on delete set null,
  plan_label text,
  plan_start date,
  plan_end date,
  notes text,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index members_library_idx on public.members (library_id);
create index members_seat_idx on public.members (seat_id) where seat_id is not null;
create unique index members_locker_unique on public.members (locker_id)
  where locker_id is not null and deleted_at is null;

-- Fee payments. No personal data here, so they stay for revenue after a member is purged.
create table public.payments (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  member_id uuid references public.members (id) on delete set null,
  kind text not null check (kind in ('new', 'renewal')),
  amount numeric(10, 2) not null check (amount >= 0),
  method text not null check (method in ('cash', 'upi', 'other')),
  months int not null check (months between 1 and 24),
  plan_label text,
  period_start date not null,
  period_end date not null,
  slot_name text,
  seat_label text,
  collected_by uuid references public.profiles (id) on delete set null,
  collected_by_name text,
  paid_at timestamptz not null default now()
);
create index payments_library_paid_idx on public.payments (library_id, paid_at);
create index payments_member_idx on public.payments (member_id);

-- Member history timeline.
create table public.member_events (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  member_id uuid not null references public.members (id) on delete cascade,
  kind text not null,
  details jsonb not null default '{}'::jsonb,
  actor_id uuid references public.profiles (id) on delete set null,
  actor_name text,
  created_at timestamptz not null default now()
);
create index member_events_member_idx on public.member_events (member_id, created_at desc);
create index member_events_library_idx on public.member_events (library_id, created_at desc);

-- -------------------------------------------------------------------- Expenses and salaries
create table public.expense_categories (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 40),
  created_at timestamptz not null default now()
);
create unique index expense_categories_unique on public.expense_categories (library_id, lower(name));

create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  category text not null check (length(trim(category)) between 1 and 40),
  amount numeric(10, 2) not null check (amount > 0),
  spent_on date not null,
  notes text,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create index expenses_library_date_idx on public.expenses (library_id, spent_on);

-- Salary records only; not linked to staff logins.
create table public.salary_staff (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  join_date date not null,
  monthly_salary numeric(10, 2) not null check (monthly_salary >= 0),
  paid_up_to date,
  created_at timestamptz not null default now()
);

-- -------------------------------------------------------------------- Messages and notifications
create table public.announcements (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  message text not null check (length(trim(message)) between 1 and 1000),
  sent_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);

create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  library_id uuid references public.libraries (id) on delete cascade,
  kind text not null check (kind in ('daily_summary', 'platform', 'system')),
  title text not null,
  body text not null,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index notifications_user_idx on public.notifications (user_id, created_at desc);

create table public.support_messages (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  message text not null check (length(trim(message)) between 1 and 2000),
  status text not null default 'open' check (status in ('open', 'closed')),
  reply text,
  replied_at timestamptz,
  created_at timestamptz not null default now()
);

-- -------------------------------------------------------------------- Platform payments and settings
create table public.platform_payments (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  plan_id uuid references public.subscription_plans (id) on delete set null,
  plan_name text,
  months int not null check (months between 1 and 24),
  seat_count int not null default 0,
  amount numeric(10, 2) not null check (amount >= 0),
  status text not null default 'created' check (status in ('created', 'paid', 'failed', 'cancelled')),
  source text not null check (source in ('razorpay', 'manual')),
  razorpay_payment_link_id text unique,
  razorpay_payment_id text,
  note text,
  period_start timestamptz,
  period_end timestamptz,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  paid_at timestamptz
);
create index platform_payments_library_idx on public.platform_payments (library_id, created_at desc);

create table public.app_settings (
  key text primary key,
  value text not null,
  updated_at timestamptz not null default now()
);

insert into public.app_settings (key, value) values
  ('daily_summary_template',
   'Today''s earning: {today_earning}. This month: {monthly_earning}. Members added today: {members_added}.');
