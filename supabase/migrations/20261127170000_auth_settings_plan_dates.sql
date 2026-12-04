-- Administration > Settings > Authentication, and changing a library's plan dates (extend or reduce).
--
-- 1. auth_require_email_verification (default on): when off, the signup_email Edge Function creates new accounts
--    already confirmed (no email). Supabase "Confirm email" stays on for the project.
-- 2. auth_show_google (default off): the app hides "Continue with Google"; the access token hook
--    public.edox_access_token_hook refuses Google (OAuth) sign-ins on the server while it is off.
-- 3. admin_set_plan_dates: new start / end dates for a library's plan (extend or reduce), logged and notified.

-- ==================================================================== Settings
insert into public.app_settings (key, value) values
  ('auth_require_email_verification', 'true'),
  ('auth_show_google', 'false')
on conflict (key) do nothing;

-- Both are on / off settings in admin_save_settings (changes are logged by the app_settings audit trigger).
do $$ declare d text := pg_get_functiondef('public.admin_save_settings'::regproc); begin
  d := replace(d, $q$elsif k in ('maintenance_mode', 'biometric_setup_allowed') then$q$,
    $q$elsif k in ('maintenance_mode', 'biometric_setup_allowed', 'auth_require_email_verification', 'auth_show_google') then$q$);
  if position('auth_show_google' in d) = 0 then raise exception 'admin_save_settings patch did not apply'; end if;
  execute d;
end $$;

-- The app reads both before sign-in (anon). Safe defaults: verification on, Google hidden.
do $$ declare d text := pg_get_functiondef('public.get_app_config'::regproc); begin
  d := replace(d, $q$'web_app_url', public.setting_text('web_app_url', ''))$q$,
    $q$'web_app_url', public.setting_text('web_app_url', ''),
    'auth_require_email_verification', public.setting_text('auth_require_email_verification', 'true') <> 'false',
    'auth_show_google', public.setting_text('auth_show_google', 'false') = 'true')$q$);
  if position('auth_show_google' in d) = 0 then raise exception 'get_app_config patch did not apply'; end if;
  execute d;
end $$;

-- ==================================================================== Sign-up without verification
-- signup_email (Edge Function) asks for a slot before creating an account: at most 5 sign-ups per hour per
-- network address (stored only as a hash).
create table public.signup_attempts (
  ip_hash text not null,
  created_at timestamptz not null default now()
);
create index signup_attempts_ip_idx on public.signup_attempts (ip_hash, created_at);
alter table public.signup_attempts enable row level security;
revoke all on public.signup_attempts from anon, authenticated;

create or replace function public.claim_signup_slot(p_ip_hash text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.signup_attempts where created_at < now() - interval '1 day';
  if (select count(*) from public.signup_attempts
      where ip_hash = p_ip_hash and created_at > now() - interval '1 hour') >= 5 then
    return false;
  end if;
  insert into public.signup_attempts (ip_hash) values (p_ip_hash);
  return true;
end $$;
revoke all on function public.claim_signup_slot(text) from public, anon, authenticated;

-- ==================================================================== Google sign-in switch (server side)
-- Supabase Auth "Customize Access Token" hook (Authentication > Hooks). While "Show Google Sign-In" is off, a
-- Google (OAuth) sign-in gets no session. Other sign-ins and token refreshes pass unchanged.
create or replace function public.edox_access_token_hook(event jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if event ->> 'authentication_method' = 'oauth'
     and coalesce((select value from public.app_settings where key = 'auth_show_google'), 'false') <> 'true' then
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'Google sign-in is turned off. Sign in with your email and password.'));
  end if;
  return event;
exception when others then
  return event; -- never lock everyone out because of an error here
end $$;
revoke all on function public.edox_access_token_hook(jsonb) from public, anon, authenticated;
grant execute on function public.edox_access_token_hook(jsonb) to supabase_auth_admin;

-- ==================================================================== Plan dates (extend or reduce)
-- Manual history rows written by admin_set_plan_dates are logged by that function (with before / after),
-- not by the generic audit trigger.
do $$ declare d text := pg_get_functiondef('public.audit_admin_change'::regproc); begin
  d := replace(d, $q$    if new.type = 'manual' then$q$,
    $q$    if new.type = 'manual' and coalesce(current_setting('edox.plan_dates_change', true), '') = '' then$q$);
  if position('edox.plan_dates_change' in d) = 0 then raise exception 'audit_admin_change patch did not apply'; end if;
  execute d;
end $$;

-- New start and end dates (India dates) for a library's plan or trial. Later end = extend, earlier = reduce.
-- Extra seats belong to the plan, so they last until the same end date. No payment or refund.
create or replace function public.admin_set_plan_dates(p_library uuid, p_start date, p_end date, p_note text default null)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  sub public.library_subscriptions;
  lib public.libraries;
  old_start date;
  old_end date;
  start_at timestamptz;
  end_at timestamptz;
  diff int;
  label text;
  note text := nullif(trim(coalesce(p_note, '')), '');
begin
  perform public.require_admin_permission('payments');
  if p_start is null or p_end is null then raise exception 'Choose the start and end dates.'; end if;
  if p_end < p_start then raise exception 'The end date cannot be before the start date.'; end if;
  select * into sub from public.library_subscriptions where library_id = p_library for update;
  select * into lib from public.libraries where id = p_library;
  if sub.library_id is null then raise exception 'Library not found.'; end if;

  old_start := (sub.starts_at at time zone 'Asia/Kolkata')::date;
  old_end := (sub.ends_at at time zone 'Asia/Kolkata')::date;
  if p_start = old_start and p_end = old_end then raise exception 'Nothing changed.'; end if;
  start_at := p_start::timestamp at time zone 'Asia/Kolkata';
  end_at := ((p_end + 1)::timestamp at time zone 'Asia/Kolkata') - interval '1 second';
  diff := p_end - old_end;
  -- "+7 days", "−1 month" style: duration_label gives "+N days".
  label := case
    when diff > 0 then public.duration_label(diff, null)
    when diff < 0 then '−' || substr(public.duration_label(-diff, null), 2)
    else 'Start date changed' end;

  update public.library_subscriptions
  set starts_at = start_at, ends_at = end_at, reminder_sent_for = null
  where library_id = p_library;
  -- A plan change waiting for the end date moves with it.
  update public.scheduled_plan_changes set effective_at = end_at where library_id = p_library and status = 'scheduled';

  perform set_config('edox.plan_dates_change', 'on', true);
  insert into public.subscription_history (library_id, type, duration_label, start_date, end_date, amount, note,
    created_by, done_by)
  values (p_library, 'manual', label, start_at, end_at, 0, note, auth.uid(), public.admin_display_name());
  perform set_config('edox.plan_dates_change', '', true);

  perform public.log_admin_action(case when diff < 0 then 'subscription_reduced' else 'subscription_extended' end,
    p_library,
    jsonb_build_object('duration', label, 'from', old_end, 'until', p_end, 'days', diff, 'note', note),
    jsonb_build_object('start', old_start, 'end', old_end),
    jsonb_build_object('start', p_start, 'end', p_end));

  insert into public.notifications (user_id, library_id, kind, title, body)
  values (lib.owner_id, lib.id, 'system', 'Plan dates changed',
    format('EDOX changed your %s dates: valid from %s till %s.', case when sub.is_trial then 'trial' else 'plan' end,
      to_char(p_start, 'DD-MM-YYYY'), to_char(p_end, 'DD-MM-YYYY')));

  return jsonb_build_object('start_date', start_at, 'end_date', end_at, 'days', diff, 'duration_label', label,
    'status', (select status from public.library_subscriptions where library_id = p_library));
end $$;
revoke all on function public.admin_set_plan_dates(uuid, date, date, text) from public, anon;
grant execute on function public.admin_set_plan_dates(uuid, date, date, text) to authenticated;
