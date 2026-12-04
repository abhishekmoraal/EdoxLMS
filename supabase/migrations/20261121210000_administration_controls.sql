-- More Administration controls (all only for platform admins; anyone else gets 403 / 42501):
--   * per library: suspend / reactivate (with a reason the owner sees), change plan and seat limit, edit name and
--     address, admin note; message one owner or a group of owners
--   * the Administration team (add / remove numbers) and an audit log of every admin action
--   * platform revenue analytics
-- A suspended library is treated like an expired one (read-only, Reactivate screen) until it is reactivated.

-- -------------------------------------------------------------------- Library columns
alter table public.libraries
  add column suspended_at timestamptz,
  add column suspended_reason text,
  add column admin_note text;

-- Suspended = not active (writes are refused everywhere through can_write_library).
create or replace function public.library_is_active(lib uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.libraries where id = lib and access_until > now() and suspended_at is null) $$;

-- -------------------------------------------------------------------- Audit log
create table public.admin_audit_log (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid references public.profiles (id) on delete set null,
  admin_name text,
  action text not null,
  library_id uuid references public.libraries (id),
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index admin_audit_log_created_idx on public.admin_audit_log (created_at desc);
create index admin_audit_log_library_idx on public.admin_audit_log (library_id, created_at desc);
alter table public.admin_audit_log enable row level security;
create policy admin_audit_log_select on public.admin_audit_log for select to authenticated
  using (public.is_platform_admin());
revoke all on public.admin_audit_log from anon;
revoke insert, update, delete on public.admin_audit_log from authenticated;

-- Name of the signed-in admin (profile name, else the name in platform_admins, else the phone).
create or replace function public.admin_display_name() returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(trim(p.full_name), ''), (select nullif(trim(pa.name), '') from public.platform_admins pa
    where pa.phone = p.phone), p.phone, 'Administration')
  from public.profiles p where p.id = auth.uid() $$;

create or replace function public.log_admin_action(p_action text, p_library uuid default null,
  p_details jsonb default '{}'::jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into public.admin_audit_log (admin_id, admin_name, action, library_id, details)
  values (auth.uid(), public.admin_display_name(), p_action, p_library, coalesce(p_details, '{}'::jsonb)) $$;

create or replace function public.require_platform_admin() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then
    raise exception 'Only Administration can do this.' using errcode = '42501';
  end if;
end $$;

-- -------------------------------------------------------------------- Library controls
create or replace function public.admin_suspend_library(p_library uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  lib public.libraries;
begin
  perform public.require_platform_admin();
  if length(trim(coalesce(p_reason, ''))) = 0 then raise exception 'Write the reason (the owner will see it).'; end if;
  select * into lib from public.libraries where id = p_library for update;
  if lib.id is null then raise exception 'Library not found.'; end if;
  update public.libraries set suspended_at = now(), suspended_reason = trim(p_reason) where id = lib.id;
  insert into public.notifications (user_id, library_id, kind, title, body)
  values (lib.owner_id, lib.id, 'system', 'Library suspended',
    format('%s has been suspended by EDOX Administration. Reason: %s', lib.name, trim(p_reason)));
  perform public.log_admin_action('library_suspended', lib.id, jsonb_build_object('reason', trim(p_reason)));
end $$;

create or replace function public.admin_reactivate_library(p_library uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  lib public.libraries;
begin
  perform public.require_platform_admin();
  select * into lib from public.libraries where id = p_library for update;
  if lib.id is null then raise exception 'Library not found.'; end if;
  update public.libraries set suspended_at = null, suspended_reason = null where id = lib.id;
  insert into public.notifications (user_id, library_id, kind, title, body)
  values (lib.owner_id, lib.id, 'system', 'Library reactivated', format('%s is active again.', lib.name));
  perform public.log_admin_action('library_reactivated', lib.id, jsonb_build_object('was', lib.suspended_reason));
end $$;

-- Plan (null = keep) and seat limit (null = no limit). Choosing a plan ends the trial.
create or replace function public.admin_set_library_plan(p_library uuid, p_plan uuid, p_seat_limit int)
returns void language plpgsql security definer set search_path = '' as $$
declare
  lib public.libraries;
  plan_name text;
begin
  perform public.require_platform_admin();
  if p_seat_limit is not null and p_seat_limit < 1 then raise exception 'The seat limit must be 1 or more.'; end if;
  select * into lib from public.libraries where id = p_library for update;
  if lib.id is null then raise exception 'Library not found.'; end if;
  if p_plan is not null then
    select name into plan_name from public.subscription_plans where id = p_plan;
    if plan_name is null then raise exception 'Plan not found.'; end if;
  end if;
  update public.libraries set plan_id = coalesce(p_plan, plan_id), seat_limit = p_seat_limit,
    is_trial = case when p_plan is not null then false else is_trial end
  where id = lib.id;
  insert into public.notifications (user_id, library_id, kind, title, body)
  values (lib.owner_id, lib.id, 'system', 'Plan updated',
    format('%s: %s%s.', lib.name, coalesce(plan_name || ', ', ''),
      case when p_seat_limit is null then 'no seat limit' else 'up to ' || p_seat_limit || ' seats' end));
  perform public.log_admin_action('plan_changed', lib.id, jsonb_build_object(
    'plan', plan_name, 'seat_limit', p_seat_limit, 'previous_seat_limit', lib.seat_limit));
end $$;

create or replace function public.admin_update_library(p_library uuid, p_name text, p_address text, p_note text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  lib public.libraries;
begin
  perform public.require_platform_admin();
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Enter the library name.'; end if;
  select * into lib from public.libraries where id = p_library for update;
  if lib.id is null then raise exception 'Library not found.'; end if;
  update public.libraries set name = trim(p_name), address = trim(coalesce(p_address, address)),
    admin_note = nullif(trim(coalesce(p_note, '')), '')
  where id = lib.id;
  perform public.log_admin_action('library_edited', lib.id, jsonb_build_object(
    'name', case when lib.name <> trim(p_name) then jsonb_build_array(lib.name, trim(p_name)) end,
    'address', case when lib.address <> trim(coalesce(p_address, lib.address))
                    then jsonb_build_array(lib.address, trim(p_address)) end,
    'note_changed', coalesce(lib.admin_note, '') <> coalesce(nullif(trim(coalesce(p_note, '')), ''), '')));
end $$;

-- -------------------------------------------------------------------- Owner messaging
-- In-app message to the owners of the given libraries (one message per owner). Returns how many were sent.
create or replace function public.admin_message_owners(p_libraries uuid[], p_title text, p_body text)
returns int language plpgsql security definer set search_path = '' as $$
declare
  n int;
begin
  perform public.require_platform_admin();
  if length(trim(coalesce(p_title, ''))) = 0 or length(trim(coalesce(p_body, ''))) = 0 then
    raise exception 'Write a title and a message.';
  end if;
  if coalesce(array_length(p_libraries, 1), 0) = 0 then raise exception 'Choose at least one library.'; end if;
  insert into public.notifications (user_id, library_id, kind, title, body)
  select distinct on (l.owner_id) l.owner_id, l.id, 'platform', trim(p_title), trim(p_body)
  from public.libraries l where l.id = any (p_libraries);
  get diagnostics n = row_count;
  perform public.log_admin_action('owners_messaged', case when array_length(p_libraries, 1) = 1
    then p_libraries[1] end, jsonb_build_object('title', trim(p_title), 'libraries', array_length(p_libraries, 1),
    'owners', n));
  return n;
end $$;

-- -------------------------------------------------------------------- Administration team
create or replace function public.admin_list_admins()
returns table (phone text, name text, created_at timestamptz, is_me boolean)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  return query select pa.phone, pa.name, pa.created_at, pa.phone = public.current_phone()
    from public.platform_admins pa order by pa.created_at;
end $$;

-- [p_phone]: 10-digit Indian mobile (91 is added).
create or replace function public.admin_add_admin(p_phone text, p_name text) returns text
language plpgsql security definer set search_path = '' as $$
declare
  digits text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  perform public.require_platform_admin();
  if length(digits) = 10 then digits := '91' || digits; end if;
  if digits !~ '^91[6-9][0-9]{9}$' then raise exception 'Enter a valid 10-digit mobile number.'; end if;
  if exists (select 1 from public.platform_admins where phone = digits) then
    raise exception 'This number is already in Administration.';
  end if;
  insert into public.platform_admins (phone, name) values (digits, nullif(trim(coalesce(p_name, '')), ''));
  perform public.log_admin_action('admin_added', null, jsonb_build_object('phone', digits, 'name', trim(p_name)));
  return digits;
end $$;

create or replace function public.admin_remove_admin(p_phone text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  if p_phone = public.current_phone() then raise exception 'You cannot remove yourself.'; end if;
  if (select count(*) from public.platform_admins) <= 1 then raise exception 'At least one admin must stay.'; end if;
  delete from public.platform_admins where phone = p_phone;
  if not found then raise exception 'Admin not found.'; end if;
  perform public.log_admin_action('admin_removed', null, jsonb_build_object('phone', p_phone));
end $$;

-- -------------------------------------------------------------------- Revenue analytics
create or replace function public.admin_revenue_report() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  this_month timestamp := date_trunc('month', now() at time zone 'Asia/Kolkata');
begin
  perform public.require_platform_admin();
  return jsonb_build_object(
    'libraries', (select count(*) from public.libraries),
    'paid_active', (select count(*) from public.libraries
      where not is_trial and access_until > now() and suspended_at is null),
    'trial_active', (select count(*) from public.libraries
      where is_trial and access_until > now() and suspended_at is null),
    'expired', (select count(*) from public.libraries where access_until <= now() and suspended_at is null),
    'suspended', (select count(*) from public.libraries where suspended_at is not null),
    'ever_paid', (select count(distinct library_id) from public.platform_payments
      where status = 'paid' and source = 'razorpay'),
    'months', (select jsonb_agg(jsonb_build_object('month', to_char(g.m, 'YYYY-MM'),
        'amount', coalesce((select sum(amount) from public.platform_payments where status = 'paid'
          and source = 'razorpay' and date_trunc('month', paid_at at time zone 'Asia/Kolkata') = g.m), 0),
        'payments', (select count(*) from public.platform_payments where status = 'paid' and source = 'razorpay'
          and date_trunc('month', paid_at at time zone 'Asia/Kolkata') = g.m)) order by g.m)
      from generate_series(this_month - interval '11 months', this_month, interval '1 month') as g (m)),
    'by_plan', coalesce((select jsonb_agg(jsonb_build_object('plan', plan, 'amount', total, 'payments', n)
        order by total desc)
      from (select coalesce(plan_name, 'Plan') as plan, sum(amount) total, count(*) n from public.platform_payments
            where status = 'paid' and source = 'razorpay' and paid_at >= (this_month - interval '11 months')
              at time zone 'Asia/Kolkata' group by 1) t), '[]'::jsonb),
    'payments', coalesce((select jsonb_agg(jsonb_build_object('library_id', p.library_id, 'library_name', l.name,
        'plan', p.plan_name, 'months', p.months, 'amount', p.amount, 'paid_at', p.paid_at) order by p.paid_at desc)
      from public.platform_payments p join public.libraries l on l.id = p.library_id
      where p.status = 'paid' and p.source = 'razorpay'
        and p.paid_at >= (this_month - interval '11 months') at time zone 'Asia/Kolkata'), '[]'::jsonb),
    'expiring', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name, 'is_trial', l.is_trial,
        'access_until', l.access_until, 'owner_phone', pr.phone) order by l.access_until)
      from public.libraries l join public.profiles pr on pr.id = l.owner_id
      where l.suspended_at is null and l.access_until > now() and l.access_until <= now() + interval '7 days'),
      '[]'::jsonb));
end $$;

-- -------------------------------------------------------------------- Admin lists show the new fields
drop function public.admin_libraries();
create function public.admin_libraries()
returns table (id uuid, name text, address text, location text, owner_name text, owner_phone text, plan_name text,
  plan_id uuid, is_trial boolean, access_until timestamptz, seat_limit integer, seat_count bigint,
  member_count bigint, created_at timestamptz, suspended_at timestamptz, suspended_reason text, admin_note text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  return query
    select l.id, l.name, l.address, l.location, p.full_name, p.phone, sp.name, l.plan_id, l.is_trial, l.access_until,
           l.seat_limit,
           (select count(*) from public.seats s where s.library_id = l.id and s.deleted_at is null),
           (select count(*) from public.members m where m.library_id = l.id and m.deleted_at is null),
           l.created_at, l.suspended_at, l.suspended_reason, l.admin_note
    from public.libraries l
    join public.profiles p on p.id = l.owner_id
    left join public.subscription_plans sp on sp.id = l.plan_id
    order by l.created_at desc;
end $$;

-- The owner and staff app learns that the library is suspended (and why).
drop function public.my_libraries();
create function public.my_libraries()
returns table (id uuid, name text, address text, location text, is_trial boolean, access_until timestamptz,
  seat_limit integer, plan_name text, reminder_days_before integer, role text, permissions jsonb,
  created_at timestamptz, suspended_reason text)
language sql stable security definer set search_path = '' as $$
  select l.id, l.name, l.address, l.location, l.is_trial, l.access_until, l.seat_limit, sp.name,
         l.reminder_days_before, 'owner', jsonb_build_object(
           'add_members', true, 'edit_members', true, 'collect_fees', true, 'edit_fees', true,
           'assign_seats', true, 'send_announcements', true, 'manage_expenses', true, 'view_insights', true),
         l.created_at, case when l.suspended_at is not null then coalesce(l.suspended_reason, 'Suspended') end
  from public.libraries l left join public.subscription_plans sp on sp.id = l.plan_id
  where l.owner_id = auth.uid()
  union all
  select l.id, l.name, l.address, l.location, l.is_trial, l.access_until, l.seat_limit, sp.name,
         l.reminder_days_before, 'staff', jsonb_build_object(
           'add_members', s.can_add_members, 'edit_members', s.can_edit_members,
           'collect_fees', s.can_collect_fees, 'edit_fees', s.can_edit_fees,
           'assign_seats', s.can_assign_seats, 'send_announcements', s.can_send_announcements,
           'manage_expenses', s.can_manage_expenses, 'view_insights', s.can_view_insights),
         l.created_at, case when l.suspended_at is not null then coalesce(l.suspended_reason, 'Suspended') end
  from public.library_staff s
  join public.libraries l on l.id = s.library_id
  left join public.subscription_plans sp on sp.id = l.plan_id
  where s.phone = public.current_phone() and l.owner_id <> auth.uid()
  order by created_at $$;

-- -------------------------------------------------------------------- Log the existing admin actions too
create or replace function public.admin_send_announcement(p_title text, p_body text) returns int
language plpgsql security definer set search_path = '' as $$
declare
  n int;
begin
  perform public.require_platform_admin();
  if length(trim(coalesce(p_title, ''))) = 0 or length(trim(coalesce(p_body, ''))) = 0 then
    raise exception 'Write a title and a message.';
  end if;
  insert into public.notifications (user_id, kind, title, body)
  select distinct owner_id, 'platform', trim(p_title), trim(p_body) from public.libraries;
  get diagnostics n = row_count;
  perform public.log_admin_action('announcement_sent', null, jsonb_build_object('title', trim(p_title), 'owners', n));
  return n;
end $$;

-- Subscription extensions, trial days, plans and settings are logged by triggers on their tables.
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
      else 'plan_edited' end, null, jsonb_build_object('plan', coalesce(new.name, old.name)));
  elsif tg_table_name = 'app_settings' then
    perform public.log_admin_action('setting_changed', null, jsonb_build_object('setting', new.key, 'value',
      left(new.value, 200)));
  end if;
  return coalesce(new, old);
end $$;

create trigger subscription_history_audit after insert on public.subscription_history
  for each row execute function public.audit_admin_change();
create trigger subscription_plans_audit after insert or update or delete on public.subscription_plans
  for each row execute function public.audit_admin_change();
create trigger app_settings_audit after insert or update on public.app_settings
  for each row execute function public.audit_admin_change();

-- -------------------------------------------------------------------- Access
revoke execute on function public.admin_display_name() from anon, public;
revoke execute on function public.log_admin_action(text, uuid, jsonb) from anon, public, authenticated;
revoke execute on function public.require_platform_admin() from anon, public;
revoke execute on function public.audit_admin_change() from anon, public, authenticated;
revoke execute on function public.admin_libraries() from anon, public;
revoke execute on function public.my_libraries() from anon, public;
do $$
declare f text;
begin
  foreach f in array array[
    'admin_suspend_library(uuid, text)', 'admin_reactivate_library(uuid)',
    'admin_set_library_plan(uuid, uuid, integer)', 'admin_update_library(uuid, text, text, text)',
    'admin_message_owners(uuid[], text, text)', 'admin_list_admins()', 'admin_add_admin(text, text)',
    'admin_remove_admin(text)', 'admin_revenue_report()', 'admin_libraries()', 'my_libraries()'] loop
    execute format('revoke execute on function public.%s from anon, public', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
