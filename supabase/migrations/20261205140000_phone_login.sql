-- Phone number login (no SMS provider needed).
--
-- * Accounts sign in with a 10-digit Indian mobile number + password. Under the hood Supabase Auth keeps email +
--   password with a made-up email: 91XXXXXXXXXX@phone.edoxlms.app (created already confirmed by the phone_auth Edge
--   Function, so no email is ever sent). profiles.login_mobile is that number: unique, set only from the auth email
--   (clients cannot write it).
-- * Old email accounts keep working until they add a mobile number + password (phone_auth "migrate"); their data
--   stays (same account id). An Administration email row gets the mobile number at that moment.
-- * Staff (library_staff.phone, stored 91XXXXXXXXXX) and Administration (platform_admins.mobile) are matched by the
--   account's login mobile. Existing Administration rows are also matched by email until the account moves to phone.
-- * Administration > Settings > Login: auth_otp_signup / auth_otp_signin (default off). When on, the phone_auth
--   Edge Function checks a 6-digit OTP (5 minutes, resend after 30 s, 5 per hour, 5 attempts) sent with MSG91.
--   Sign-in OTP is enforced by edox_access_token_hook: a direct password sign-in of a phone account is refused.
-- * Members: email is optional now (mobile stays required and unique per library). The Member App APIs also match
--   by mobile number and return it.

-- ==================================================================== Helpers
-- 10-digit Indian mobile number from any input (+91, 0 prefix, spaces), or null.
create or replace function public.normalize_mobile(p text) returns text
language plpgsql immutable set search_path = '' as $$
declare
  d text := regexp_replace(coalesce(p, ''), '\D', '', 'g');
begin
  if length(d) = 12 and d like '91%' then d := substr(d, 3); end if;
  if length(d) = 11 and d like '0%' then d := substr(d, 2); end if;
  return case when d ~ '^[6-9][0-9]{9}$' then d end;
end $$;

-- The made-up login email of a mobile number.
create or replace function public.phone_login_email(p_mobile text) returns text
language sql immutable set search_path = '' as $$ select '91' || p_mobile || '@phone.edoxlms.app' $$;

-- The mobile number inside a login email, or null for a real email.
create or replace function public.mobile_of_login_email(p_email text) returns text
language sql immutable set search_path = '' as $$
  select substring(lower(coalesce(p_email, '')) from '^91([6-9][0-9]{9})@phone\.edoxlms\.app$') $$;

-- ==================================================================== Profiles
alter table public.profiles add column if not exists login_mobile text;
alter table public.profiles drop constraint if exists profiles_login_mobile_check;
alter table public.profiles add constraint profiles_login_mobile_check
  check (login_mobile is null or login_mobile ~ '^[6-9][0-9]{9}$');
create unique index if not exists profiles_login_mobile_unique on public.profiles (login_mobile)
  where login_mobile is not null;

-- New account / changed email: the profile row. A phone account's made-up email is never stored as its email; the
-- old real email of a moved account stays.
create or replace function public.handle_auth_user() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  typed text := public.normalize_mobile(new.raw_user_meta_data ->> 'mobile');
  phone_login text := public.mobile_of_login_email(new.email);
begin
  insert into public.profiles (id, phone, email, full_name, mobile, login_mobile)
  values (new.id, new.phone, case when phone_login is null then lower(new.email) end,
          nullif(trim(coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name', '')), ''),
          coalesce(phone_login, typed), phone_login)
  on conflict (id) do update set phone = excluded.phone,
    email = coalesce(excluded.email, public.profiles.email),
    full_name = coalesce(public.profiles.full_name, excluded.full_name),
    mobile = coalesce(excluded.login_mobile, public.profiles.mobile, excluded.mobile),
    login_mobile = excluded.login_mobile;
  return new;
end $$;

-- The signed-in account's login mobile (10 digits), null for an old email account.
create or replace function public.current_login_mobile() returns text
language sql stable security definer set search_path = '' as $$
  select login_mobile from public.profiles where id = auth.uid() $$;
revoke all on function public.current_login_mobile() from public, anon;
grant execute on function public.current_login_mobile() to authenticated;

-- Sign in: tells "no account with this number" from "wrong password" (like email_login_status).
create or replace function public.phone_login_status(p_mobile text) returns text
language sql stable security definer set search_path = '' as $$
  select case when exists (select 1 from auth.users u
      where u.email = public.phone_login_email(public.normalize_mobile(p_mobile)) and u.deleted_at is null)
    then 'password' else 'not_found' end $$;
revoke all on function public.phone_login_status(text) from public;
grant execute on function public.phone_login_status(text) to anon, authenticated;

-- Server only (phone_auth): the account id when the password is right, else null.
create or replace function public.phone_password_user(p_mobile text, p_password text) returns uuid
language sql stable security definer set search_path = '' as $$
  select u.id from auth.users u
  where u.email = public.phone_login_email(public.normalize_mobile(p_mobile)) and u.deleted_at is null
    and (u.banned_until is null or u.banned_until < now())
    and coalesce(u.encrypted_password, '') <> ''
    and u.encrypted_password = extensions.crypt(coalesce(p_password, ''), u.encrypted_password)
  limit 1 $$;
revoke all on function public.phone_password_user(text, text) from public, anon, authenticated;

-- ==================================================================== OTP codes (phone_auth only)
create table if not exists public.phone_otps (
  id bigint generated always as identity primary key,
  mobile text not null check (mobile ~ '^[6-9][0-9]{9}$'),
  purpose text not null check (purpose in ('signup', 'signin', 'reset', 'migrate')),
  code_hash text not null,
  attempts int not null default 0,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_at timestamptz
);
create index if not exists phone_otps_mobile_idx on public.phone_otps (mobile, created_at desc);
alter table public.phone_otps enable row level security;
revoke all on public.phone_otps from anon, authenticated;

-- A new code may be sent: 30 seconds after the last one, at most 5 an hour per number. Older codes of the same
-- purpose stop working.
create or replace function public.phone_otp_issue(p_mobile text, p_purpose text, p_code_hash text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  last_at timestamptz;
  new_id bigint;
begin
  perform pg_advisory_xact_lock(hashtext('phone_otp:' || p_mobile));
  delete from public.phone_otps where created_at < now() - interval '1 day';
  select max(created_at) into last_at from public.phone_otps where mobile = p_mobile;
  if last_at > now() - interval '30 seconds' then
    return jsonb_build_object('ok', false, 'code', 'WAIT',
      'wait_seconds', ceil(30 - extract(epoch from now() - last_at))::int);
  end if;
  if (select count(*) from public.phone_otps where mobile = p_mobile and created_at > now() - interval '1 hour') >= 5 then
    return jsonb_build_object('ok', false, 'code', 'TOO_MANY');
  end if;
  update public.phone_otps set used_at = now()
  where mobile = p_mobile and purpose = p_purpose and used_at is null;
  insert into public.phone_otps (mobile, purpose, code_hash, expires_at)
  values (p_mobile, p_purpose, p_code_hash, now() + interval '5 minutes') returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id);
end $$;

-- The message could not be sent: the code does not count.
create or replace function public.phone_otp_release(p_id bigint) returns void
language sql security definer set search_path = '' as $$ delete from public.phone_otps where id = p_id $$;

-- Checks a code without using it up: ok (with its id), wrong (attempts left), expired (no live code) or blocked
-- (5 wrong attempts: ask for a new code).
create or replace function public.phone_otp_verify(p_mobile text, p_purpose text, p_code_hash text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  o public.phone_otps;
begin
  select * into o from public.phone_otps
  where mobile = p_mobile and purpose = p_purpose and used_at is null and expires_at > now()
  order by created_at desc limit 1 for update;
  if o.id is null then return jsonb_build_object('status', 'expired'); end if;
  if o.attempts >= 5 then
    update public.phone_otps set used_at = now() where id = o.id;
    return jsonb_build_object('status', 'blocked');
  end if;
  if o.code_hash = p_code_hash then return jsonb_build_object('status', 'ok', 'id', o.id); end if;
  update public.phone_otps set attempts = attempts + 1,
    used_at = case when attempts + 1 >= 5 then now() end
  where id = o.id;
  return jsonb_build_object('status', case when o.attempts + 1 >= 5 then 'blocked' else 'wrong' end,
    'left', greatest(4 - o.attempts, 0));
end $$;

-- After a right code: used up when the whole step worked, else one more attempt counted (e.g. a wrong password).
create or replace function public.phone_otp_finish(p_id bigint, p_success boolean) returns void
language sql security definer set search_path = '' as $$
  update public.phone_otps set
    used_at = case when p_success or attempts + 1 >= 5 then now() else used_at end,
    attempts = case when p_success then attempts else attempts + 1 end
  where id = p_id $$;

revoke all on function public.phone_otp_issue(text, text, text) from public, anon, authenticated;
revoke all on function public.phone_otp_release(bigint) from public, anon, authenticated;
revoke all on function public.phone_otp_verify(text, text, text) from public, anon, authenticated;
revoke all on function public.phone_otp_finish(bigint, boolean) from public, anon, authenticated;

-- ==================================================================== Staff: matched by phone
alter table public.library_staff drop constraint if exists library_staff_email_required;
create unique index if not exists library_staff_phone_unique on public.library_staff (library_id, phone);
create index if not exists library_staff_phone_idx on public.library_staff (phone);

-- Email (optional now) stored lowercase; a changed mobile number unlinks the old account.
create or replace function public.library_staff_normalize() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.email := nullif(lower(trim(coalesce(new.email, ''))), '');
  if tg_op = 'UPDATE' and new.phone is distinct from old.phone then
    new.user_id := null;
    new.linked_at := null;
  end if;
  if tg_op = 'INSERT' then
    new.user_id := null; -- linked by the server on the staff member's login, never by the client
    new.linked_at := null;
  end if;
  return new;
end $$;

drop policy if exists staff_select on public.library_staff;
drop function if exists public.is_my_staff_row(uuid, text);

-- True when the staff row belongs to the signed-in account (linked id, or the account's login mobile).
create function public.is_my_staff_row(s_user uuid, s_phone text) returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and (s_user = auth.uid()
    or (s_phone is not null and s_phone = '91' || public.current_login_mobile())) $$;
revoke all on function public.is_my_staff_row(uuid, text) from public, anon;
grant execute on function public.is_my_staff_row(uuid, text) to authenticated;

create policy staff_select on public.library_staff for select to authenticated
  using (public.is_library_owner(library_id) or public.is_my_staff_row(user_id, phone) or public.is_platform_admin());

create or replace function public.is_library_user(lib uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_library_owner(lib) or exists (
    select 1 from public.library_staff s
    where s.library_id = lib and public.is_my_staff_row(s.user_id, s.phone)) $$;

create or replace function public.has_library_permission(lib uuid, perm text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_library_owner(lib) or exists (
    select 1 from public.library_staff s
    where s.library_id = lib and public.is_my_staff_row(s.user_id, s.phone) and case perm
      when 'add_members' then s.can_add_members
      when 'edit_members' then s.can_edit_members
      when 'collect_fees' then s.can_collect_fees
      when 'edit_fees' then s.can_edit_fees
      when 'assign_seats' then s.can_assign_seats
      when 'send_announcements' then s.can_send_announcements
      when 'manage_expenses' then s.can_manage_expenses
      when 'view_insights' then s.can_view_insights
      when 'mark_attendance' then s.can_mark_attendance
      when 'delete_members' then s.can_delete_members
      else false end) $$;

create or replace function public.my_libraries()
returns table(id uuid, name text, address text, location text, is_trial boolean, access_until timestamptz,
  seat_limit integer, plan_name text, reminder_days_before integer, role text, permissions jsonb,
  created_at timestamptz, suspended_reason text, latitude double precision, longitude double precision,
  attendance_radius_m integer)
language sql stable security definer set search_path = '' as $$
  select l.id, l.name, l.address, l.location, l.is_trial, l.access_until, l.seat_limit, sp.name,
         l.reminder_days_before, 'owner', jsonb_build_object(
           'add_members', true, 'edit_members', true, 'collect_fees', true, 'edit_fees', true,
           'assign_seats', true, 'send_announcements', true, 'manage_expenses', true, 'view_insights', true,
           'mark_attendance', true, 'delete_members', true),
         l.created_at, case when l.suspended_at is not null then coalesce(l.suspended_reason, 'Suspended') end,
         l.latitude, l.longitude, l.attendance_radius_m
  from public.libraries l left join public.subscription_plans sp on sp.id = l.plan_id
  where l.owner_id = auth.uid()
  union all
  select l.id, l.name, l.address, l.location, l.is_trial, l.access_until, l.seat_limit, sp.name,
         l.reminder_days_before, 'staff', jsonb_build_object(
           'add_members', s.can_add_members, 'edit_members', s.can_edit_members,
           'collect_fees', s.can_collect_fees, 'edit_fees', s.can_edit_fees,
           'assign_seats', s.can_assign_seats, 'send_announcements', s.can_send_announcements,
           'manage_expenses', s.can_manage_expenses, 'view_insights', s.can_view_insights,
           'mark_attendance', s.can_mark_attendance, 'delete_members', s.can_delete_members),
         l.created_at, case when l.suspended_at is not null then coalesce(l.suspended_reason, 'Suspended') end,
         l.latitude, l.longitude, l.attendance_radius_m
  from public.library_staff s
  join public.libraries l on l.id = s.library_id
  left join public.subscription_plans sp on sp.id = l.plan_id
  where public.is_my_staff_row(s.user_id, s.phone) and l.owner_id <> auth.uid()
  order by created_at
$$;

-- Name written in member history and activity: the profile name, else the staff record's name, else the email or
-- mobile number.
create or replace function public.actor_name() returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(trim(p.full_name), ''),
    (select s.name from public.library_staff s where public.is_my_staff_row(s.user_id, s.phone) limit 1),
    p.email, '+91' || p.login_mobile, '+' || p.phone, 'Unknown')
  from public.profiles p where p.id = auth.uid() $$;

-- ==================================================================== Administration: matched by phone
alter table public.platform_admins add column if not exists id uuid not null default gen_random_uuid();
alter table public.platform_admins add column if not exists mobile text;
alter table public.admin_permissions add column if not exists admin_id uuid;
update public.admin_permissions ap set admin_id = pa.id from public.platform_admins pa where pa.email = ap.email;
delete from public.admin_permissions where admin_id is null;
alter table public.admin_permissions drop constraint if exists admin_permissions_email_fkey;
alter table public.admin_permissions drop constraint if exists admin_permissions_pkey;
alter table public.admin_permissions drop column if exists email;
alter table public.admin_permissions alter column admin_id set not null;
alter table public.admin_permissions add primary key (admin_id);
alter table public.platform_admins drop constraint if exists platform_admins_pkey;
alter table public.platform_admins add primary key (id);
alter table public.platform_admins alter column email drop not null;
alter table public.admin_permissions add constraint admin_permissions_admin_id_fkey
  foreign key (admin_id) references public.platform_admins (id) on delete cascade;
create unique index if not exists platform_admins_email_unique on public.platform_admins (email)
  where email is not null;
create unique index if not exists platform_admins_mobile_unique on public.platform_admins (mobile)
  where mobile is not null;
alter table public.platform_admins add constraint platform_admins_mobile_check
  check (mobile is null or mobile ~ '^[6-9][0-9]{9}$');
alter table public.platform_admins add constraint platform_admins_login_check
  check (mobile is not null or email is not null);

-- The signed-in account's Administration row: by login mobile, or (an old email account) by its email.
create or replace function public.my_admin_id() returns uuid
language sql stable security definer set search_path = '' as $$
  select pa.id from public.platform_admins pa join public.profiles p on p.id = auth.uid()
  where (pa.mobile is not null and pa.mobile = p.login_mobile) or (pa.email is not null and pa.email = p.email)
  order by (pa.mobile is not distinct from p.login_mobile) desc
  limit 1 $$;
revoke all on function public.my_admin_id() from public, anon;
grant execute on function public.my_admin_id() to authenticated;

create or replace function public.is_platform_admin() returns boolean
language sql stable security definer set search_path = '' as $$ select public.my_admin_id() is not null $$;

create or replace function public.has_admin_permission(perm text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.admin_permissions ap
    where ap.admin_id = public.my_admin_id() and case perm
      when 'plans' then ap.plans when 'libraries' then ap.libraries when 'payments' then ap.payments
      when 'settings' then ap.settings when 'announcements' then ap.announcements when 'team' then ap.team
      else false end) $$;

create or replace function public.admin_display_name() returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(trim(p.full_name), ''),
    (select nullif(trim(pa.name), '') from public.platform_admins pa where pa.id = public.my_admin_id()),
    p.email, '+91' || p.login_mobile, 'Administration')
  from public.profiles p where p.id = auth.uid() $$;

-- Who an Administration row is, for the activity log.
create or replace function public.admin_log_identity(pa public.platform_admins) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_strip_nulls(jsonb_build_object('phone', '91' || pa.mobile, 'email', pa.email, 'name', pa.name)) $$;

drop function if exists public.admin_list_admins();
create function public.admin_list_admins()
returns table(id uuid, mobile text, email text, name text, created_at timestamptz, is_me boolean, permissions jsonb)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  return query select pa.id, pa.mobile, pa.email, pa.name, pa.created_at, pa.id = public.my_admin_id(),
      public.admin_permissions_json(ap)
    from public.platform_admins pa left join public.admin_permissions ap on ap.admin_id = pa.id
    order by pa.created_at;
end $$;

drop function if exists public.admin_set_permissions_row(text, jsonb);
create or replace function public.admin_set_permissions_row(p_admin uuid, p_permissions jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into public.admin_permissions (admin_id, plans, libraries, payments, settings, announcements, team, updated_at)
  values (p_admin, coalesce((p_permissions ->> 'plans')::boolean, false),
    coalesce((p_permissions ->> 'libraries')::boolean, false), coalesce((p_permissions ->> 'payments')::boolean, false),
    coalesce((p_permissions ->> 'settings')::boolean, false),
    coalesce((p_permissions ->> 'announcements')::boolean, false), coalesce((p_permissions ->> 'team')::boolean, false),
    now())
  on conflict (admin_id) do update set plans = excluded.plans, libraries = excluded.libraries,
    payments = excluded.payments, settings = excluded.settings, announcements = excluded.announcements,
    team = excluded.team, updated_at = now() $$;

-- Adds a mobile number to Administration. Returns the new row's id.
drop function if exists public.admin_add_admin(text, text, jsonb);
create function public.admin_add_admin(p_mobile text, p_name text, p_permissions jsonb default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  m text := public.normalize_mobile(p_mobile);
  row public.platform_admins;
begin
  perform public.require_admin_permission('team');
  if m is null then raise exception 'Enter a valid 10-digit mobile number.'; end if;
  if exists (select 1 from public.platform_admins where mobile = m) then
    raise exception 'This mobile number is already in Administration.';
  end if;
  insert into public.platform_admins (mobile, name) values (m, nullif(trim(coalesce(p_name, '')), ''))
  returning * into row;
  perform public.admin_set_permissions_row(row.id, coalesce(p_permissions,
    '{"libraries": true, "payments": true, "announcements": true}'::jsonb));
  perform public.log_admin_action('admin_added', null, public.admin_log_identity(row), null,
    (select public.admin_permissions_json(ap) from public.admin_permissions ap where ap.admin_id = row.id));
  return row.id;
end $$;

drop function if exists public.admin_set_permissions(text, jsonb);
create function public.admin_set_permissions(p_admin uuid, p_permissions jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  row public.platform_admins;
  before jsonb;
begin
  perform public.require_admin_permission('team');
  select * into row from public.platform_admins where id = p_admin;
  if row.id is null then raise exception 'Admin not found.'; end if;
  select public.admin_permissions_json(ap) into before from public.admin_permissions ap where ap.admin_id = p_admin;
  if coalesce((p_permissions ->> 'team')::boolean, false) is false and not exists (
      select 1 from public.admin_permissions where team and admin_id <> p_admin) then
    raise exception 'At least one admin must keep the Team permission.';
  end if;
  perform public.admin_set_permissions_row(p_admin, p_permissions);
  perform public.log_admin_action('admin_permissions_changed', null, public.admin_log_identity(row), before,
    (select public.admin_permissions_json(ap) from public.admin_permissions ap where ap.admin_id = p_admin));
end $$;

drop function if exists public.admin_remove_admin(text);
create function public.admin_remove_admin(p_admin uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  row public.platform_admins;
begin
  perform public.require_admin_permission('team');
  if p_admin = public.my_admin_id() then raise exception 'You cannot remove yourself.'; end if;
  if (select count(*) from public.platform_admins) <= 1 then raise exception 'At least one admin must stay.'; end if;
  if not exists (select 1 from public.admin_permissions where team and admin_id <> p_admin) then
    raise exception 'At least one admin must keep the Team permission.';
  end if;
  delete from public.platform_admins where id = p_admin returning * into row;
  if row.id is null then raise exception 'Admin not found.'; end if;
  perform public.log_admin_action('admin_removed', null, public.admin_log_identity(row));
end $$;

revoke all on function public.admin_list_admins() from public, anon;
revoke all on function public.admin_set_permissions_row(uuid, jsonb) from public, anon, authenticated;
revoke all on function public.admin_add_admin(text, text, jsonb) from public, anon;
revoke all on function public.admin_set_permissions(uuid, jsonb) from public, anon;
revoke all on function public.admin_remove_admin(uuid) from public, anon;
revoke all on function public.admin_log_identity(public.platform_admins) from public, anon, authenticated;
grant execute on function public.admin_list_admins() to authenticated;
grant execute on function public.admin_add_admin(text, text, jsonb) to authenticated;
grant execute on function public.admin_set_permissions(uuid, jsonb) to authenticated;
grant execute on function public.admin_remove_admin(uuid) to authenticated;

-- Server only (phone_auth "migrate"): after an old email account moved to phone login, its Administration row (if
-- any) gets the mobile number.
create or replace function public.link_phone_login(p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  p public.profiles;
begin
  select * into p from public.profiles where id = p_user;
  if p.login_mobile is null or p.email is null then return; end if;
  update public.platform_admins set mobile = p.login_mobile
  where email = p.email and mobile is null
    and not exists (select 1 from public.platform_admins o where o.mobile = p.login_mobile);
end $$;
revoke all on function public.link_phone_login(uuid) from public, anon, authenticated;

-- ==================================================================== Roles
-- Links the signed-in account to staff rows with its login mobile (first login), then lists every role.
-- needs_phone_login: an old email account that has not moved to phone login yet.
create or replace function public.get_my_roles() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  me text := public.current_email();
  mob text := public.current_login_mobile();
begin
  if auth.uid() is null then return '{}'::jsonb; end if;
  if mob is not null then
    update public.library_staff set user_id = auth.uid(), linked_at = now()
    where phone = '91' || mob and user_id is null;
  end if;
  return jsonb_build_object(
    'is_admin', public.is_platform_admin(),
    'needs_mobile', (select mobile is null from public.profiles where id = auth.uid()),
    'needs_phone_login', mob is null,
    'email', me,
    'mobile', coalesce(mob, (select mobile from public.profiles where id = auth.uid())),
    'permissions', (select public.admin_permissions_json(ap) from public.admin_permissions ap
      where ap.admin_id = public.my_admin_id()),
    'owned', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
        'suspended', l.suspended_at is not null) order by l.created_at)
      from public.libraries l where l.owner_id = auth.uid()), '[]'::jsonb),
    'staff', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
        'suspended', l.suspended_at is not null) order by l.created_at)
      from public.library_staff s join public.libraries l on l.id = s.library_id
      where public.is_my_staff_row(s.user_id, s.phone) and l.owner_id <> auth.uid()), '[]'::jsonb));
end $$;

-- ==================================================================== Settings > Login
create or replace function public.admin_save_settings(p_values jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  k text;
  v text;
  ints constant text[] := array['device_limit', 'grace_days', 'plan_reminder_days', 'member_data_retention_days',
    'bin_retention_days', 'otp_resend_seconds', 'otp_max_wrong_attempts', 'otp_block_minutes',
    'max_libraries_per_account', 'max_staff_per_library', 'free_trial_days'];
  texts constant text[] := array['maintenance_message', 'support_whatsapp', 'support_email', 'web_app_url',
    'daily_summary_template'];
  limit_n int;
begin
  perform public.require_admin_permission('settings');
  for k, v in select key, coalesce(value #>> '{}', '') from jsonb_each(coalesce(p_values, '{}'::jsonb)) loop
    v := trim(v);
    if k = any (ints) then
      if v !~ '^[0-9]{1,5}$' then raise exception 'Enter a whole number for %.', k; end if;
      if k = 'device_limit' and v::int not between 1 and 20 then raise exception 'Device limit must be 1 to 20.'; end if;
      if k = 'otp_resend_seconds' and v::int not between 30 and 600 then
        raise exception 'OTP resend wait must be 30 to 600 seconds.';
      end if;
      if k = 'otp_max_wrong_attempts' and v::int not between 3 and 20 then
        raise exception 'Wrong OTP attempts must be 3 to 20.';
      end if;
      if k in ('max_libraries_per_account', 'max_staff_per_library', 'otp_block_minutes') and v::int < 1 then
        raise exception '% must be at least 1.', k;
      end if;
    elsif k in ('payment_mode_android', 'payment_mode_ios') then
      if v not in ('razorpay', 'web', 'off') then raise exception 'Payment mode must be razorpay, web or off.'; end if;
    elsif k = 'payment_mode_web' then
      if v not in ('razorpay', 'off') then raise exception 'Web payment mode must be razorpay or off.'; end if;
    elsif k in ('maintenance_mode', 'biometric_setup_allowed', 'auth_require_email_verification', 'auth_show_google',
                'auth_otp_signup', 'auth_otp_signin') then
      if v not in ('true', 'false') then raise exception '% must be on or off.', k; end if;
    elsif k in ('min_version_android', 'min_version_ios') then
      if v !~ '^[0-9]+\.[0-9]+\.[0-9]+$' then raise exception 'Enter a version like 1.2.0.'; end if;
    elsif k = 'support_email' and v <> '' and v !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      raise exception 'Enter a valid support email.';
    elsif k = 'support_whatsapp' and v <> '' and v !~ '^[0-9]{10,13}$' then
      raise exception 'Enter the support WhatsApp number with digits only.';
    elsif k = 'web_app_url' and v <> '' and v !~ '^https?://[^ ]+$' then
      raise exception 'Enter the website address starting with https://.';
    elsif k = 'biometric_server_address' then
      if v <> '' and v !~ '^[A-Za-z0-9.-]{3,100}$' then
        raise exception 'Enter the server address without http://, like adms.example.com.';
      end if;
    elsif k = 'biometric_server_port' then
      if v !~ '^[0-9]{1,5}$' or v::int not between 1 and 65535 then raise exception 'Enter a port from 1 to 65535.'; end if;
    elsif not (k = any (texts)) then
      raise exception 'Unknown setting %.', k;
    end if;
    insert into public.app_settings (key, value, updated_at) values (k, v, now())
    on conflict (key) do update set value = excluded.value, updated_at = now()
    where public.app_settings.value is distinct from excluded.value;
  end loop;

  if p_values ? 'device_limit' then
    limit_n := public.setting_int('device_limit', 3);
    perform public.trim_user_sessions(s.user_id, limit_n)
    from (select user_id from auth.sessions group by user_id having count(*) > limit_n) s;
  end if;
end $$;

create or replace function public.get_app_config() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'maintenance_mode', public.setting_text('maintenance_mode', 'false') = 'true',
    'maintenance_message', public.setting_text('maintenance_message', ''),
    'min_version_android', public.setting_text('min_version_android', '1.0.0'),
    'min_version_ios', public.setting_text('min_version_ios', '1.0.0'),
    'payment_mode_android', public.setting_text('payment_mode_android', 'razorpay'),
    'payment_mode_ios', public.setting_text('payment_mode_ios', 'razorpay'),
    'payment_mode_web', public.setting_text('payment_mode_web', 'razorpay'),
    'device_limit', public.setting_int('device_limit', 3),
    'grace_days', public.setting_int('grace_days', 3),
    'otp_resend_seconds', public.setting_int('otp_resend_seconds', 60),
    'support_whatsapp', public.setting_text('support_whatsapp', ''),
    'support_email', public.setting_text('support_email', ''),
    'web_app_url', public.setting_text('web_app_url', ''),
    'auth_require_email_verification', public.setting_text('auth_require_email_verification', 'true') <> 'false',
    'auth_show_google', public.setting_text('auth_show_google', 'false') = 'true',
    'auth_otp_signup', public.setting_text('auth_otp_signup', 'false') = 'true',
    'auth_otp_signin', public.setting_text('auth_otp_signin', 'false') = 'true') $$;

-- Every new access token: Google is refused while it is off, and while "Require OTP on sign in" is on a phone account
-- cannot sign in with only its password (phone_auth checks the OTP and opens the session another way). Token
-- refreshes are not affected.
create or replace function public.edox_access_token_hook(event jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if event ->> 'authentication_method' = 'oauth'
     and coalesce((select value from public.app_settings where key = 'auth_show_google'), 'false') <> 'true' then
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'Google sign-in is turned off. Sign in with your mobile number and password.'));
  end if;
  if event ->> 'authentication_method' = 'password'
     and coalesce((select value from public.app_settings where key = 'auth_otp_signin'), 'false') = 'true'
     and exists (select 1 from public.profiles p
                 where p.id = (event ->> 'user_id')::uuid and p.login_mobile is not null) then
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'OTP_REQUIRED: Enter the OTP sent to your mobile number to sign in.'));
  end if;
  return event;
exception when others then
  return event;
end $$;

-- ==================================================================== Members: email optional
create or replace function public.check_member_email() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.email := nullif(lower(trim(coalesce(new.email, ''))), '');
  return new;
end $$;

-- ==================================================================== Member App APIs: by mobile too
create or replace function public.memberships_for_email(p_email text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'library_id', l.id, 'library_name', l.name, 'member_id', m.id, 'member_name', m.full_name,
    'mobile', m.mobile, 'email', m.email,
    'valid_until', (select max(ms.end_date) from public.member_shifts ms where ms.member_id = m.id),
    'active', exists (select 1 from public.member_shifts ms where ms.member_id = m.id
      and ms.start_date <= (now() at time zone 'Asia/Kolkata')::date
      and ms.end_date >= (now() at time zone 'Asia/Kolkata')::date))), '[]'::jsonb)
  from public.members m join public.libraries l on l.id = m.library_id
  where m.email = lower(trim(p_email)) and m.deleted_at is null and m.personal_data_removed_at is null $$;

create or replace function public.memberships_for_mobile(p_mobile text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'library_id', l.id, 'library_name', l.name, 'member_id', m.id, 'member_name', m.full_name,
    'mobile', m.mobile, 'email', m.email,
    'valid_until', (select max(ms.end_date) from public.member_shifts ms where ms.member_id = m.id),
    'active', exists (select 1 from public.member_shifts ms where ms.member_id = m.id
      and ms.start_date <= (now() at time zone 'Asia/Kolkata')::date
      and ms.end_date >= (now() at time zone 'Asia/Kolkata')::date))), '[]'::jsonb)
  from public.members m join public.libraries l on l.id = m.library_id
  where m.mobile = public.normalize_mobile(p_mobile) and m.deleted_at is null and m.personal_data_removed_at is null $$;
revoke all on function public.memberships_for_email(text) from public, anon, authenticated;
revoke all on function public.memberships_for_mobile(text) from public, anon, authenticated;

-- QR attendance: the member is found by mobile number when given, else by email.
drop function if exists public.record_qr_attendance(text, text, text, jsonb, double precision, double precision,
  double precision, double precision, text);
create function public.record_qr_attendance(p_code text, p_email text, p_device_id text, p_device_info jsonb,
  p_lat double precision, p_lng double precision, p_accuracy double precision, p_distance double precision,
  p_nonce text, p_mobile text default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  lib public.libraries;
  m public.members;
  bound public.member_attendance_devices;
  qr jsonb;
  open_row public.attendance;
  today date := (now() at time zone 'Asia/Kolkata')::date;
  mob text := public.normalize_mobile(p_mobile);
  result jsonb;
begin
  if p_nonce is null or length(p_nonce) < 16 then raise exception 'BAD_REQUEST: Missing request id.'; end if;
  insert into public.attendance_nonces (nonce) values (p_nonce) on conflict do nothing;
  if not found then raise exception 'REPLAY: This request was already used.'; end if;

  qr := public.attendance_qr_for_code(p_code);
  select * into lib from public.libraries where id = (qr ->> 'library_id')::uuid;
  if lib.id is null then raise exception 'INVALID_QR: This QR is not valid. Scan the QR at the library gate.'; end if;
  if lib.suspended_at is not null or not public.library_is_active(lib.id) then
    raise exception 'LIBRARY_INACTIVE: This library is not active right now.';
  end if;
  if p_distance is null or p_distance > lib.attendance_radius_m then
    raise exception 'OUT_OF_RANGE: You are not at the library.';
  end if;

  select * into m from public.members
  where library_id = lib.id and deleted_at is null and personal_data_removed_at is null
    and case when mob is not null then mobile = mob else email = lower(trim(coalesce(p_email, ''))) end;
  if m.id is null then raise exception 'NOT_MEMBER: You are not a member of this library.'; end if;
  if not exists (select 1 from public.member_shifts ms where ms.member_id = m.id
                 and ms.start_date <= today and ms.end_date >= today) then
    raise exception 'PLAN_EXPIRED: Plan expired';
  end if;

  select * into bound from public.member_attendance_devices where member_id = m.id;
  if bound.member_id is null then
    insert into public.member_attendance_devices (member_id, library_id, device_id, device_info)
    values (m.id, lib.id, p_device_id, coalesce(p_device_info, '{}'::jsonb));
  elsif bound.device_id <> p_device_id then
    raise exception 'DEVICE_NOT_ALLOWED: This phone is not registered for attendance. Ask the library to reset it.';
  end if;

  if exists (select 1 from public.attendance a where a.member_id = m.id
             and greatest(a.check_in_at, coalesce(a.check_out_at, a.check_in_at)) > now() - interval '1 minute') then
    raise exception 'TOO_SOON: Already marked. Try again in a minute.';
  end if;

  perform pg_advisory_xact_lock(hashtext('attendance:' || m.id::text));
  select * into open_row from public.attendance a
  where a.member_id = m.id and a.check_out_at is null and a.day >= today - 1
    and a.check_in_at > now() - interval '20 hours'
  order by a.check_in_at desc limit 1;

  if qr ->> 'kind' = 'out' then
    if open_row.id is null then
      raise exception 'NOT_CHECKED_IN: You have not checked in yet. Scan the IN QR when you arrive.';
    end if;
    update public.attendance set check_out_at = now() where id = open_row.id;
    result := jsonb_build_object('action', 'check_out', 'at', now(), 'check_in_at', open_row.check_in_at);
  else
    if open_row.id is not null then
      raise exception 'ALREADY_IN: You are already checked in. Scan the OUT QR when you leave.';
    end if;
    insert into public.attendance (library_id, member_id, day, source, device_id, latitude, longitude, accuracy_m,
      distance_m)
    values (lib.id, m.id, today, 'qr', p_device_id, p_lat, p_lng, p_accuracy, p_distance);
    result := jsonb_build_object('action', 'check_in', 'at', now());
  end if;
  return result || jsonb_build_object('qr', qr ->> 'kind', 'member_name', m.full_name, 'library_name', lib.name,
    'mobile', m.mobile);
end $$;
revoke all on function public.record_qr_attendance(text, text, text, jsonb, double precision, double precision,
  double precision, double precision, text, text) from public, anon, authenticated;

-- Attendance history: by mobile number when given, else by email. Every row also carries the member's mobile.
drop function if exists public.member_attendance_history(text, uuid, date, date, int, timestamptz);
create function public.member_attendance_history(p_email text, p_library uuid default null,
  p_from date default null, p_to date default null, p_limit int default 50, p_before timestamptz default null,
  p_mobile text default null)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  today date := (now() at time zone 'Asia/Kolkata')::date;
  v_to date := coalesce(p_to, today);
  v_from date := coalesce(p_from, coalesce(p_to, today) - 30);
  v_limit int := least(greatest(coalesce(p_limit, 50), 1), 100);
  mob text := public.normalize_mobile(p_mobile);
  members uuid[];
  rows jsonb;
  n int;
begin
  select array_agg(m.id) into members from public.members m
  where m.deleted_at is null and m.personal_data_removed_at is null
    and case when mob is not null then m.mobile = mob else m.email = lower(trim(coalesce(p_email, ''))) end
    and (p_library is null or m.library_id = p_library);
  if members is null then return null; end if;

  select coalesce(jsonb_agg(v.row order by v.check_in_at desc), '[]'::jsonb), count(*) into rows, n
  from (
    select a.check_in_at, jsonb_build_object(
      'id', a.id,
      'library_id', a.library_id,
      'library_name', l.name,
      'date', a.day,
      'check_in_at', to_char(a.check_in_at at time zone 'Asia/Kolkata', 'YYYY-MM-DD"T"HH24:MI:SS') || '+05:30',
      'check_out_at', case when a.check_out_at is null then null
        else to_char(a.check_out_at at time zone 'Asia/Kolkata', 'YYYY-MM-DD"T"HH24:MI:SS') || '+05:30' end,
      'duration_minutes', case when a.check_out_at is null then null
        else floor(extract(epoch from (a.check_out_at - a.check_in_at)) / 60)::int end,
      'status', 'present',
      'mobile', mm.mobile) as row
    from public.attendance a
    join public.libraries l on l.id = a.library_id
    join public.members mm on mm.id = a.member_id
    where a.member_id = any (members)
      and a.day between v_from and v_to
      and (p_before is null or a.check_in_at < p_before)
    order by a.check_in_at desc
    limit v_limit + 1
  ) v;

  -- One extra row tells whether there is more; it is not returned.
  if n > v_limit then
    rows := rows - v_limit;
  end if;
  return jsonb_build_object('attendance', rows, 'has_more', n > v_limit);
end $$;
revoke all on function public.member_attendance_history(text, uuid, date, date, int, timestamptz, text)
  from public, anon, authenticated;
