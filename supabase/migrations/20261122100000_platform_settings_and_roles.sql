-- Platform settings, Administration permissions and activity log, device sessions, single login roles,
-- account limits, OTP rules, web payment hand-off tokens and data retention.

-- ==================================================================== Settings
insert into public.app_settings (key, value) values
  ('device_limit', '3'),
  ('payment_mode_android', 'razorpay'),
  ('payment_mode_ios', 'razorpay'),
  ('payment_mode_web', 'razorpay'),
  ('grace_days', '3'),
  ('plan_reminder_days', '7'),
  ('maintenance_mode', 'false'),
  ('maintenance_message', 'EDOX Library is under maintenance. Please try again in a little while.'),
  ('min_version_android', '1.0.0'),
  ('min_version_ios', '1.0.0'),
  ('member_data_retention_days', '30'),
  ('bin_retention_days', '30'),
  ('otp_resend_seconds', '60'),
  ('otp_max_wrong_attempts', '5'),
  ('otp_block_minutes', '30'),
  ('max_libraries_per_account', '5'),
  ('max_staff_per_library', '10'),
  ('support_whatsapp', ''),
  ('support_email', ''),
  ('web_app_url', 'http://localhost:8080')
on conflict (key) do nothing;

create or replace function public.setting_text(p_key text, p_default text) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select value from public.app_settings where key = p_key), p_default) $$;

create or replace function public.setting_int(p_key text, p_default int) returns int
language sql stable security definer set search_path = '' as $$
  select coalesce((select case when value ~ '^-?[0-9]+$' then value::int end from public.app_settings where key = p_key),
                  p_default) $$;

revoke execute on function public.setting_text(text, text) from public, anon, authenticated;
revoke execute on function public.setting_int(text, int) from public, anon, authenticated;

-- Settings every app may read (also before sign in): maintenance, versions, payment modes, support contact.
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
    'web_app_url', public.setting_text('web_app_url', '')) $$;
grant execute on function public.get_app_config() to anon, authenticated;

-- ==================================================================== Administration permissions
create table public.admin_permissions (
  phone text primary key references public.platform_admins (phone) on delete cascade,
  plans boolean not null default false,
  libraries boolean not null default false,
  payments boolean not null default false,
  settings boolean not null default false,
  announcements boolean not null default false,
  team boolean not null default false,
  updated_at timestamptz not null default now()
);
alter table public.admin_permissions enable row level security;
revoke all on public.admin_permissions from anon, authenticated;
grant select on public.admin_permissions to authenticated;
create policy admin_permissions_select on public.admin_permissions for select to authenticated
  using (public.is_platform_admin());

-- Admins that exist today keep full control.
insert into public.admin_permissions (phone, plans, libraries, payments, settings, announcements, team)
select phone, true, true, true, true, true, true from public.platform_admins
on conflict (phone) do nothing;

create or replace function public.has_admin_permission(perm text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.admin_permissions ap join public.profiles p on p.phone = ap.phone
    where p.id = auth.uid() and case perm
      when 'plans' then ap.plans when 'libraries' then ap.libraries when 'payments' then ap.payments
      when 'settings' then ap.settings when 'announcements' then ap.announcements when 'team' then ap.team
      else false end) $$;

create or replace function public.require_admin_permission(perm text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.has_admin_permission(perm) then
    raise exception 'You do not have the "%" permission in Administration.', perm using errcode = '42501';
  end if;
end $$;
revoke execute on function public.require_admin_permission(text) from public, anon;

-- Each Administration action checks its own permission (reading stays open to every admin).
do $$
declare
  f record;
  def text;
begin
  for f in select * from (values
      ('admin_suspend_library', 'libraries'), ('admin_reactivate_library', 'libraries'),
      ('admin_update_library', 'libraries'), ('admin_message_owners', 'announcements'),
      ('admin_send_announcement', 'announcements'), ('admin_reply_support', 'libraries'),
      ('admin_set_trial_days', 'settings')) as t (name, perm) loop
    select pg_get_functiondef(p.oid) into def from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = f.name;
    if def is null then continue; end if;
    def := replace(def, 'perform public.require_platform_admin();',
                   format('perform public.require_admin_permission(%L);', f.perm));
    def := replace(def, 'not public.is_platform_admin()', format('not public.has_admin_permission(%L)', f.perm));
    execute def;
  end loop;
end $$;

-- Plans and settings: only admins with that permission may change them.
drop policy if exists plans_insert on public.subscription_plans;
drop policy if exists plans_update on public.subscription_plans;
drop policy if exists plans_delete on public.subscription_plans;
create policy plans_insert on public.subscription_plans for insert to authenticated
  with check (public.has_admin_permission('plans'));
create policy plans_update on public.subscription_plans for update to authenticated
  using (public.has_admin_permission('plans')) with check (public.has_admin_permission('plans'));
create policy plans_delete on public.subscription_plans for delete to authenticated
  using (public.has_admin_permission('plans'));
drop policy if exists app_settings_update on public.app_settings;
create policy app_settings_update on public.app_settings for update to authenticated
  using (public.has_admin_permission('settings')) with check (public.has_admin_permission('settings'));

-- ==================================================================== Activity log (who, what, before / after)
alter table public.admin_audit_log rename to admin_activity_log;
alter table public.admin_activity_log add column before jsonb, add column after jsonb;
alter policy admin_audit_log_select on public.admin_activity_log rename to admin_activity_log_select;

drop function public.log_admin_action(text, uuid, jsonb);
create function public.log_admin_action(p_action text, p_library uuid default null,
  p_details jsonb default '{}'::jsonb, p_before jsonb default null, p_after jsonb default null) returns void
language sql security definer set search_path = '' as $$
  insert into public.admin_activity_log (admin_id, admin_name, action, library_id, details, before, after)
  values (auth.uid(), public.admin_display_name(), p_action, p_library, coalesce(p_details, '{}'::jsonb),
          p_before, p_after) $$;
revoke execute on function public.log_admin_action(text, uuid, jsonb, jsonb, jsonb) from public, anon, authenticated;

-- Plans and settings changes keep the old and the new values.
create or replace function public.audit_admin_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then return coalesce(new, old); end if; -- only actions done in the app
  if tg_table_name = 'subscription_history' then
    if new.type = 'manual' then
      perform public.log_admin_action('subscription_extended', new.library_id, jsonb_build_object(
        'duration', new.duration_label, 'until', new.end_date, 'note', new.note));
    end if;
  elsif tg_table_name = 'subscription_plans' then
    perform public.log_admin_action(case tg_op when 'INSERT' then 'plan_created' when 'DELETE' then 'plan_deleted'
      else 'plan_edited' end, null, jsonb_build_object('plan', coalesce(new.name, old.name)),
      case when tg_op <> 'INSERT' then to_jsonb(old) - 'created_at' - 'updated_at' end,
      case when tg_op <> 'DELETE' then to_jsonb(new) - 'created_at' - 'updated_at' end);
  elsif tg_table_name = 'app_settings' then
    if old.value is distinct from new.value then
      perform public.log_admin_action('setting_changed', null, jsonb_build_object('setting', new.key),
        jsonb_build_object(new.key, left(old.value, 300)), jsonb_build_object(new.key, left(new.value, 300)));
    end if;
  end if;
  return coalesce(new, old);
end $$;

-- ==================================================================== Settings saved by Administration
-- Checks every value, saves them, and applies a lower device limit at once.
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
    elsif k in ('maintenance_mode', 'biometric_setup_allowed') then
      if v not in ('true', 'false') then raise exception '% must be on or off.', k; end if;
    elsif k in ('min_version_android', 'min_version_ios') then
      if v !~ '^[0-9]+\.[0-9]+\.[0-9]+$' then raise exception 'Enter a version like 1.2.0.'; end if;
    elsif k = 'support_email' and v <> '' and v !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
      raise exception 'Enter a valid support email.';
    elsif k = 'support_whatsapp' and v <> '' and v !~ '^[0-9]{10,13}$' then
      raise exception 'Enter the support WhatsApp number with digits only.';
    elsif k = 'web_app_url' and v <> '' and v !~ '^https?://[^ ]+$' then
      raise exception 'Enter the website address starting with https://.';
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

-- ==================================================================== Device sessions (all apps and roles together)
create table public.user_sessions (
  session_id uuid primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  platform text,
  device_name text,
  user_agent text,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  ended_at timestamptz,
  end_reason text
);
create index user_sessions_user_idx on public.user_sessions (user_id, created_at desc);
alter table public.user_sessions enable row level security;
revoke all on public.user_sessions from anon, authenticated;
grant select on public.user_sessions to authenticated;
create policy user_sessions_select on public.user_sessions for select to authenticated
  using (user_id = (select auth.uid()) or public.is_platform_admin());

-- Keeps the newest [keep] sessions of a user and signs the older ones out.
create or replace function public.trim_user_sessions(p_user uuid, keep int) returns int
language plpgsql security definer set search_path = '' as $$
declare
  n int;
begin
  perform set_config('edox.session_end_reason', 'device_limit', true);
  delete from auth.sessions where id in (
    select id from auth.sessions where user_id = p_user order by created_at desc, id desc offset greatest(keep, 1));
  get diagnostics n = row_count;
  perform set_config('edox.session_end_reason', '', true);
  return n;
end $$;
revoke execute on function public.trim_user_sessions(uuid, int) from public, anon, authenticated;

-- A session that ends (sign out, device limit, expiry) is marked ended in user_sessions.
create or replace function public.on_auth_session_ended() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.user_sessions set ended_at = now(),
    end_reason = coalesce(nullif(current_setting('edox.session_end_reason', true), ''), 'signed_out')
  where session_id = old.id and ended_at is null;
  return old;
exception when others then
  raise warning 'user_sessions end: %', sqlerrm; -- never block a sign out
  return old;
end $$;
create trigger edox_session_ended after delete on auth.sessions
  for each row execute function public.on_auth_session_ended();

-- Every new sign in (any app) is recorded, and the oldest sessions beyond the limit are removed on the server,
-- so the limit holds even if an app does not ask for it.
create or replace function public.on_auth_session_created() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.user_sessions (session_id, user_id, user_agent, created_at)
  values (new.id, new.user_id, left(new.user_agent, 300), coalesce(new.created_at, now()))
  on conflict (session_id) do nothing;
  perform public.trim_user_sessions(new.user_id, public.setting_int('device_limit', 3));
  return new;
exception when others then
  raise warning 'device limit: %', sqlerrm; -- never block a sign in
  return new;
end $$;
create trigger edox_session_created after insert on auth.sessions
  for each row execute function public.on_auth_session_created();

-- The app says which platform and device the current session is.
create or replace function public.register_session(p_platform text, p_device text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare
  sid uuid := nullif(auth.jwt() ->> 'session_id', '')::uuid;
begin
  if auth.uid() is null or sid is null then return; end if;
  insert into public.user_sessions (session_id, user_id, platform, device_name)
  values (sid, auth.uid(), left(p_platform, 20), left(p_device, 80))
  on conflict (session_id) do update set platform = excluded.platform,
    device_name = coalesce(excluded.device_name, public.user_sessions.device_name), last_seen_at = now();
end $$;
grant execute on function public.register_session(text, text) to authenticated;

-- Kept for older app versions: the limit is now applied by the trigger.
create or replace function public.enforce_device_limit() returns integer
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then return 0; end if;
  return public.trim_user_sessions(auth.uid(), public.setting_int('device_limit', 3));
end $$;

-- ==================================================================== Single login: the roles of this number
create or replace function public.get_my_roles() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'is_admin', public.is_platform_admin(),
    'permissions', (select jsonb_build_object('plans', ap.plans, 'libraries', ap.libraries, 'payments', ap.payments,
        'settings', ap.settings, 'announcements', ap.announcements, 'team', ap.team)
      from public.admin_permissions ap join public.profiles p on p.phone = ap.phone where p.id = auth.uid()),
    'owned', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
        'suspended', l.suspended_at is not null) order by l.created_at)
      from public.libraries l where l.owner_id = auth.uid()), '[]'::jsonb),
    'staff', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
        'suspended', l.suspended_at is not null) order by l.created_at)
      from public.library_staff s join public.libraries l on l.id = s.library_id
      where s.phone = public.current_phone() and l.owner_id <> auth.uid()), '[]'::jsonb)) $$;
grant execute on function public.get_my_roles() to authenticated;

-- ==================================================================== Suspended libraries: no reading either
create or replace function public.can_read_library(lib uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_platform_admin()
      or (public.is_library_user(lib)
          and not exists (select 1 from public.libraries where id = lib and suspended_at is not null)) $$;

-- ==================================================================== Account limits
create or replace function public.check_library_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  n int := public.setting_int('max_libraries_per_account', 5);
begin
  perform pg_advisory_xact_lock(hashtext('libraries:' || new.owner_id::text));
  if (select count(*) from public.libraries where owner_id = new.owner_id) >= n then
    raise exception 'LIBRARY_LIMIT: One account can have at most % libraries.', n;
  end if;
  return new;
end $$;
create trigger libraries_limit before insert on public.libraries
  for each row execute function public.check_library_limit();

create or replace function public.check_staff_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  n int := public.setting_int('max_staff_per_library', 10);
begin
  perform pg_advisory_xact_lock(hashtext('staff:' || new.library_id::text));
  if (select count(*) from public.library_staff where library_id = new.library_id) >= n then
    raise exception 'STAFF_LIMIT: A library can have at most % staff members.', n;
  end if;
  return new;
end $$;
create trigger library_staff_limit before insert on public.library_staff
  for each row execute function public.check_staff_limit();

-- ==================================================================== OTP rules
create table public.otp_attempts (
  phone text primary key,
  failures int not null default 0,
  first_failure_at timestamptz,
  blocked_until timestamptz,
  updated_at timestamptz not null default now()
);
alter table public.otp_attempts enable row level security;
revoke all on public.otp_attempts from anon, authenticated;

-- Null when this number may sign in, otherwise the time the block ends.
create or replace function public.otp_blocked_until(p_phone text) returns timestamptz
language sql stable security definer set search_path = '' as $$
  select blocked_until from public.otp_attempts where phone = p_phone and blocked_until > now() $$;

-- A wrong OTP: after the allowed number of wrong attempts the number is blocked for a while.
create or replace function public.otp_record_failure(p_phone text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  max_n int := public.setting_int('otp_max_wrong_attempts', 5);
  block_m int := public.setting_int('otp_block_minutes', 30);
  row public.otp_attempts;
begin
  insert into public.otp_attempts (phone) values (p_phone) on conflict (phone) do nothing;
  select * into row from public.otp_attempts where phone = p_phone for update;
  -- A new count starts after a block ends, or when the last wrong code is older than the block time.
  if row.blocked_until <= now() or row.first_failure_at is null
     or row.first_failure_at < now() - make_interval(mins => block_m) then
    row.failures := 0;
    row.first_failure_at := now();
    row.blocked_until := null;
  end if;
  row.failures := row.failures + 1;
  if row.failures >= max_n then row.blocked_until := now() + make_interval(mins => block_m); end if;
  update public.otp_attempts set failures = row.failures, first_failure_at = row.first_failure_at,
    blocked_until = row.blocked_until, updated_at = now() where phone = p_phone;
  return jsonb_build_object('failures', row.failures, 'left', greatest(max_n - row.failures, 0),
    'blocked_until', row.blocked_until);
end $$;

create or replace function public.otp_record_success(p_phone text) returns void
language sql security definer set search_path = '' as $$
  delete from public.otp_attempts where phone = p_phone $$;

revoke execute on function public.otp_blocked_until(text) from public, anon, authenticated;
revoke execute on function public.otp_record_failure(text) from public, anon, authenticated;
revoke execute on function public.otp_record_success(text) from public, anon, authenticated;

-- Sending: the resend wait comes from Administration, and a blocked number gets no new codes.
create or replace function public.claim_otp_send(p_phone text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  new_id bigint;
  wait_s int := public.setting_int('otp_resend_seconds', 60);
  blocked timestamptz := public.otp_blocked_until(p_phone);
begin
  perform pg_advisory_xact_lock(hashtext('otp:' || p_phone));
  if blocked is not null then
    return jsonb_build_object('ok', false, 'message', format('Too many wrong OTPs. Try again after %s.',
      to_char(blocked at time zone 'Asia/Kolkata', 'HH12:MI AM')));
  end if;
  delete from public.otp_send_log where phone = p_phone and sent_at < now() - interval '1 day';
  if exists (select 1 from public.otp_send_log where phone = p_phone
             and sent_at > now() - make_interval(secs => wait_s)) then
    return jsonb_build_object('ok', false, 'message',
      format('Please wait %s seconds before asking for a new OTP.', wait_s));
  end if;
  if (select count(*) from public.otp_send_log where phone = p_phone and sent_at > now() - interval '1 hour') >= 5 then
    return jsonb_build_object('ok', false, 'message', 'Too many OTP requests. Please try again after an hour.');
  end if;
  insert into public.otp_send_log (phone) values (p_phone) returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id);
end $$;

-- ==================================================================== Web payment hand-off (app -> website)
-- One-time tokens: only the SHA-256 hash is stored; valid about 2 minutes; used once.
create table public.web_handoff_tokens (
  id uuid primary key default gen_random_uuid(),
  token_hash text not null unique,
  user_id uuid not null references auth.users (id) on delete cascade,
  library_id uuid not null references public.libraries (id),
  intent jsonb not null default '{}'::jsonb,
  expires_at timestamptz not null,
  used_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.web_handoff_tokens enable row level security;
revoke all on public.web_handoff_tokens from anon, authenticated;

-- Marks the token used and returns who it belongs to; null when it is unknown, used or expired.
create or replace function public.redeem_handoff_token(p_hash text) returns jsonb
language sql security definer set search_path = '' as $$
  update public.web_handoff_tokens set used_at = now()
  where token_hash = p_hash and used_at is null and expires_at > now()
  returning jsonb_build_object('user_id', user_id, 'library_id', library_id, 'intent', intent) $$;
revoke execute on function public.redeem_handoff_token(text) from public, anon, authenticated;

-- ==================================================================== Data retention
-- Members whose last shift ended long ago lose their personal details (payments and invoices are kept).
alter table public.members add column personal_data_removed_at timestamptz;
alter table public.members drop constraint members_mobile_check;
alter table public.members add constraint members_mobile_check
  check (mobile ~ '^[6-9][0-9]{9}$' or personal_data_removed_at is not null);
drop index public.members_mobile_unique;
create unique index members_mobile_unique on public.members (library_id, mobile)
  where deleted_at is null and personal_data_removed_at is null;

create or replace function public.remove_member_personal_data(p_member uuid) returns void
language sql security definer set search_path = '' as $$
  update public.members set full_name = 'Removed member', mobile = '-', alt_mobile = null, email = null,
    address = null, aadhaar = null, notes = null, biometric_user_id = null, personal_data_removed_at = now()
  where id = p_member and personal_data_removed_at is null $$;
revoke execute on function public.remove_member_personal_data(uuid) from public, anon, authenticated;

create or replace function public.apply_data_retention() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  member_days int := public.setting_int('member_data_retention_days', 30);
  bin_days int := public.setting_int('bin_retention_days', 30);
  expired int := 0;
  binned int := 0;
  seats int := 0;
  m record;
begin
  -- Expired members: every shift ended more than [member_days] days ago (or none at all).
  for m in
    select mb.id from public.members mb
    where mb.personal_data_removed_at is null and mb.deleted_at is null
      and coalesce((select max(ms.end_date) from public.member_shifts ms where ms.member_id = mb.id),
                   (mb.created_at at time zone 'Asia/Kolkata')::date)
          < (now() at time zone 'Asia/Kolkata')::date - member_days
  loop
    perform public.remove_member_personal_data(m.id);
    expired := expired + 1;
  end loop;
  -- Bin: members deleted more than [bin_days] days ago are emptied (details removed; payments kept).
  for m in
    select id from public.members where deleted_at is not null and personal_data_removed_at is null
      and deleted_at < now() - make_interval(days => bin_days)
  loop
    perform public.remove_member_personal_data(m.id);
    binned := binned + 1;
  end loop;
  delete from public.seats where deleted_at is not null and deleted_at < now() - make_interval(days => bin_days);
  get diagnostics seats = row_count;
  return jsonb_build_object('expired_members', expired, 'bin_members', binned, 'bin_seats', seats);
end $$;
revoke execute on function public.apply_data_retention() from public, anon, authenticated;

-- ==================================================================== Old, unused functions
drop function if exists public.grant_trial_subscription(uuid);
drop function if exists public.get_my_library_id();
drop function if exists public.quote_plans(uuid, integer);
alter function public.trigger_set_updated_at set search_path = '';
alter function public.seed_initial_shifts set search_path = '';
