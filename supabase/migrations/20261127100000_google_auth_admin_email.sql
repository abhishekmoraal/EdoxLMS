-- Google Sign-In: profiles keep the Google email; the mobile number typed at sign-up is a contact number only
-- (it is NOT verified, so it never grants staff access). Administration is matched by email.
-- Start fresh: the old phone-OTP admin rows are removed; the first admin is added by email.

-- ==================================================================== Profiles
alter table public.profiles
  add column email text,
  add column mobile text check (mobile is null or mobile ~ '^[6-9][0-9]{9}$');
update public.profiles p set email = lower(u.email) from auth.users u where u.id = p.id and u.email is not null;
create index profiles_email_idx on public.profiles (email);

create or replace function public.handle_auth_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, phone, email, full_name)
  values (new.id, new.phone, lower(new.email),
          nullif(trim(coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name', '')), ''))
  on conflict (id) do update set phone = excluded.phone, email = excluded.email,
    full_name = coalesce(public.profiles.full_name, excluded.full_name);
  return new;
end $$;
drop trigger if exists on_auth_user_email_changed on auth.users;
create trigger on_auth_user_email_changed after update of email on auth.users
  for each row execute function public.handle_auth_user();

create or replace function public.current_email() returns text
language sql stable security definer set search_path = '' as $$
  select email from public.profiles where id = auth.uid() $$;

-- Sign-up: the mobile number (10-digit Indian) is required before the app continues.
create or replace function public.save_my_profile(p_mobile text, p_name text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  digits text := regexp_replace(coalesce(p_mobile, ''), '\D', '', 'g');
begin
  if auth.uid() is null then raise exception 'Sign in first.'; end if;
  if length(digits) = 12 and digits like '91%' then digits := substr(digits, 3); end if;
  if digits !~ '^[6-9][0-9]{9}$' then raise exception 'Enter a valid 10-digit mobile number.'; end if;
  update public.profiles set mobile = digits,
    full_name = coalesce(nullif(trim(coalesce(p_name, '')), ''), full_name)
  where id = auth.uid();
end $$;
grant execute on function public.save_my_profile(text, text) to authenticated;

-- ==================================================================== Administration by email
alter table public.admin_permissions drop constraint admin_permissions_phone_fkey;
delete from public.admin_permissions;
delete from public.platform_admins;
alter table public.admin_permissions drop constraint admin_permissions_pkey, drop column phone,
  add column email text primary key check (email = lower(email));
alter table public.platform_admins drop constraint platform_admins_pkey, drop column phone,
  add column email text primary key check (email = lower(email) and email like '%@%');
alter table public.admin_permissions add constraint admin_permissions_email_fkey
  foreign key (email) references public.platform_admins (email) on delete cascade;

insert into public.platform_admins (email, name) values ('abhishekmoraal@gmail.com', null);
insert into public.admin_permissions (email, plans, libraries, payments, settings, announcements, team)
values ('abhishekmoraal@gmail.com', true, true, true, true, true, true);

create or replace function public.is_platform_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.platform_admins pa join public.profiles p on p.email = pa.email
                 where p.id = auth.uid()) $$;

create or replace function public.has_admin_permission(perm text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.admin_permissions ap join public.profiles p on p.email = ap.email
    where p.id = auth.uid() and case perm
      when 'plans' then ap.plans when 'libraries' then ap.libraries when 'payments' then ap.payments
      when 'settings' then ap.settings when 'announcements' then ap.announcements when 'team' then ap.team
      else false end) $$;

create or replace function public.admin_display_name() returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(trim(p.full_name), ''), (select nullif(trim(pa.name), '') from public.platform_admins pa
    where pa.email = p.email), p.email, 'Administration')
  from public.profiles p where p.id = auth.uid() $$;

-- Roles: also says whether the mobile number is still missing (sign-up).
create or replace function public.get_my_roles() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'is_admin', public.is_platform_admin(),
    'needs_mobile', (select mobile is null from public.profiles where id = auth.uid()),
    'email', public.current_email(),
    'permissions', (select public.admin_permissions_json(ap)
      from public.admin_permissions ap join public.profiles p on p.email = ap.email where p.id = auth.uid()),
    'owned', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
        'suspended', l.suspended_at is not null) order by l.created_at)
      from public.libraries l where l.owner_id = auth.uid()), '[]'::jsonb),
    -- Staff are matched by a verified phone number only (Google accounts have none yet).
    'staff', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
        'suspended', l.suspended_at is not null) order by l.created_at)
      from public.library_staff s join public.libraries l on l.id = s.library_id
      where public.current_phone() is not null and s.phone = public.current_phone() and l.owner_id <> auth.uid()),
      '[]'::jsonb)) $$;

drop function if exists public.admin_list_admins();
create function public.admin_list_admins()
returns table (email text, name text, created_at timestamptz, is_me boolean, permissions jsonb)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  return query select pa.email, pa.name, pa.created_at, pa.email = public.current_email(),
      public.admin_permissions_json(ap)
    from public.platform_admins pa left join public.admin_permissions ap on ap.email = pa.email
    order by pa.created_at;
end $$;
grant execute on function public.admin_list_admins() to authenticated;

drop function if exists public.admin_set_permissions_row(text, jsonb);
create function public.admin_set_permissions_row(p_email text, p_permissions jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into public.admin_permissions (email, plans, libraries, payments, settings, announcements, team, updated_at)
  values (p_email, coalesce((p_permissions ->> 'plans')::boolean, false),
    coalesce((p_permissions ->> 'libraries')::boolean, false), coalesce((p_permissions ->> 'payments')::boolean, false),
    coalesce((p_permissions ->> 'settings')::boolean, false),
    coalesce((p_permissions ->> 'announcements')::boolean, false), coalesce((p_permissions ->> 'team')::boolean, false),
    now())
  on conflict (email) do update set plans = excluded.plans, libraries = excluded.libraries,
    payments = excluded.payments, settings = excluded.settings, announcements = excluded.announcements,
    team = excluded.team, updated_at = now() $$;
revoke execute on function public.admin_set_permissions_row(text, jsonb) from public, anon, authenticated;

drop function if exists public.admin_add_admin(text, text, jsonb);
create function public.admin_add_admin(p_email text, p_name text, p_permissions jsonb default null) returns text
language plpgsql security definer set search_path = '' as $$
declare
  e text := lower(trim(coalesce(p_email, '')));
begin
  perform public.require_admin_permission('team');
  if e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Enter a valid email (the Google account).'; end if;
  if exists (select 1 from public.platform_admins where email = e) then
    raise exception 'This email is already in Administration.';
  end if;
  insert into public.platform_admins (email, name) values (e, nullif(trim(coalesce(p_name, '')), ''));
  perform public.admin_set_permissions_row(e, coalesce(p_permissions,
    '{"libraries": true, "payments": true, "announcements": true}'::jsonb));
  perform public.log_admin_action('admin_added', null, jsonb_build_object('email', e, 'name', trim(p_name)),
    null, (select public.admin_permissions_json(ap) from public.admin_permissions ap where ap.email = e));
  return e;
end $$;
grant execute on function public.admin_add_admin(text, text, jsonb) to authenticated;

drop function if exists public.admin_set_permissions(text, jsonb);
create function public.admin_set_permissions(p_email text, p_permissions jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  before jsonb;
begin
  perform public.require_admin_permission('team');
  if not exists (select 1 from public.platform_admins where email = p_email) then raise exception 'Admin not found.'; end if;
  select public.admin_permissions_json(ap) into before from public.admin_permissions ap where ap.email = p_email;
  if coalesce((p_permissions ->> 'team')::boolean, false) is false and not exists (
      select 1 from public.admin_permissions where team and email <> p_email) then
    raise exception 'At least one admin must keep the Team permission.';
  end if;
  perform public.admin_set_permissions_row(p_email, p_permissions);
  perform public.log_admin_action('admin_permissions_changed', null, jsonb_build_object('email', p_email), before,
    (select public.admin_permissions_json(ap) from public.admin_permissions ap where ap.email = p_email));
end $$;
grant execute on function public.admin_set_permissions(text, jsonb) to authenticated;

drop function if exists public.admin_remove_admin(text);
create function public.admin_remove_admin(p_email text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_admin_permission('team');
  if p_email = public.current_email() then raise exception 'You cannot remove yourself.'; end if;
  if (select count(*) from public.platform_admins) <= 1 then raise exception 'At least one admin must stay.'; end if;
  if not exists (select 1 from public.admin_permissions where team and email <> p_email) then
    raise exception 'At least one admin must keep the Team permission.';
  end if;
  delete from public.platform_admins where email = p_email;
  if not found then raise exception 'Admin not found.'; end if;
  perform public.log_admin_action('admin_removed', null, jsonb_build_object('email', p_email));
end $$;
grant execute on function public.admin_remove_admin(text) to authenticated;

-- Owner contact in Administration: the sign-up mobile (or the old verified phone), and the email.
do $$
declare
  f text;
  def text;
begin
  foreach f in array array['admin_dashboard', 'admin_revenue_report'] loop
    select pg_get_functiondef(p.oid) into def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = f;
    def := replace(def, '''owner_phone'', p.phone', '''owner_phone'', coalesce(p.mobile, p.phone)');
    def := replace(def, '''owner_phone'', pr.phone', '''owner_phone'', coalesce(pr.mobile, pr.phone)');
    execute def;
  end loop;
end $$;

drop function public.admin_libraries();
create function public.admin_libraries()
returns table (id uuid, name text, address text, location text, owner_name text, owner_phone text, plan_name text,
  plan_id uuid, is_trial boolean, access_until timestamptz, seat_limit integer, seat_count bigint,
  member_count bigint, created_at timestamptz, suspended_at timestamptz, suspended_reason text, admin_note text,
  included_seats integer, extra_seats integer, status text, scheduled_plan text, scheduled_at timestamptz,
  starts_at timestamptz, owner_email text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  return query
    select l.id, l.name, l.address, l.location, p.full_name, coalesce(p.mobile, p.phone), sp.name, l.plan_id,
           l.is_trial, l.access_until, l.seat_limit,
           (select count(*) from public.seats s where s.library_id = l.id and s.deleted_at is null),
           (select count(*) from public.members m where m.library_id = l.id and m.deleted_at is null),
           l.created_at, l.suspended_at, l.suspended_reason, l.admin_note,
           ls.included_seats, ls.extra_seats, public.subscription_status(ls.ends_at, ls.is_trial),
           (select p2.name from public.scheduled_plan_changes c join public.subscription_plans p2 on p2.id = c.plan_id
            where c.library_id = l.id and c.status = 'scheduled'),
           (select c.effective_at from public.scheduled_plan_changes c where c.library_id = l.id and c.status = 'scheduled'),
           ls.starts_at, p.email
    from public.libraries l
    join public.profiles p on p.id = l.owner_id
    left join public.library_subscriptions ls on ls.library_id = l.id
    left join public.subscription_plans sp on sp.id = l.plan_id
    order by l.created_at desc;
end $$;
revoke execute on function public.admin_libraries() from public, anon;
grant execute on function public.admin_libraries() to authenticated;
