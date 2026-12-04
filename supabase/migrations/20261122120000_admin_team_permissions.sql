-- Administration team members with permissions (plans, libraries, payments, settings, announcements, team).
-- Only admins with the "team" permission can add, remove or change members; one member always keeps "team".

create or replace function public.admin_permissions_json(p public.admin_permissions) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('plans', coalesce(p.plans, false), 'libraries', coalesce(p.libraries, false),
    'payments', coalesce(p.payments, false), 'settings', coalesce(p.settings, false),
    'announcements', coalesce(p.announcements, false), 'team', coalesce(p.team, false)) $$;

drop function if exists public.admin_list_admins();
create function public.admin_list_admins()
returns table (phone text, name text, created_at timestamptz, is_me boolean, permissions jsonb)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  return query select pa.phone, pa.name, pa.created_at, pa.phone = public.current_phone(),
      public.admin_permissions_json(ap)
    from public.platform_admins pa left join public.admin_permissions ap on ap.phone = pa.phone
    order by pa.created_at;
end $$;
grant execute on function public.admin_list_admins() to authenticated;

create or replace function public.admin_set_permissions_row(p_phone text, p_permissions jsonb) returns void
language sql security definer set search_path = '' as $$
  insert into public.admin_permissions (phone, plans, libraries, payments, settings, announcements, team, updated_at)
  values (p_phone, coalesce((p_permissions ->> 'plans')::boolean, false),
    coalesce((p_permissions ->> 'libraries')::boolean, false), coalesce((p_permissions ->> 'payments')::boolean, false),
    coalesce((p_permissions ->> 'settings')::boolean, false),
    coalesce((p_permissions ->> 'announcements')::boolean, false), coalesce((p_permissions ->> 'team')::boolean, false),
    now())
  on conflict (phone) do update set plans = excluded.plans, libraries = excluded.libraries,
    payments = excluded.payments, settings = excluded.settings, announcements = excluded.announcements,
    team = excluded.team, updated_at = now() $$;
revoke execute on function public.admin_set_permissions_row(text, jsonb) from public, anon, authenticated;

-- [p_phone]: 10-digit Indian mobile (91 is added). New members get only the permissions given.
drop function if exists public.admin_add_admin(text, text);
create function public.admin_add_admin(p_phone text, p_name text, p_permissions jsonb default null) returns text
language plpgsql security definer set search_path = '' as $$
declare
  digits text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  perform public.require_admin_permission('team');
  if length(digits) = 10 then digits := '91' || digits; end if;
  if digits !~ '^91[6-9][0-9]{9}$' then raise exception 'Enter a valid 10-digit mobile number.'; end if;
  if exists (select 1 from public.platform_admins where phone = digits) then
    raise exception 'This number is already in Administration.';
  end if;
  insert into public.platform_admins (phone, name) values (digits, nullif(trim(coalesce(p_name, '')), ''));
  perform public.admin_set_permissions_row(digits, coalesce(p_permissions,
    '{"libraries": true, "payments": true, "announcements": true}'::jsonb));
  perform public.log_admin_action('admin_added', null, jsonb_build_object('phone', digits, 'name', trim(p_name)),
    null, (select public.admin_permissions_json(ap) from public.admin_permissions ap where ap.phone = digits));
  return digits;
end $$;
grant execute on function public.admin_add_admin(text, text, jsonb) to authenticated;

create or replace function public.admin_set_permissions(p_phone text, p_permissions jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  before jsonb;
begin
  perform public.require_admin_permission('team');
  if not exists (select 1 from public.platform_admins where phone = p_phone) then raise exception 'Admin not found.'; end if;
  select public.admin_permissions_json(ap) into before from public.admin_permissions ap where ap.phone = p_phone;
  if coalesce((p_permissions ->> 'team')::boolean, false) is false and not exists (
      select 1 from public.admin_permissions where team and phone <> p_phone) then
    raise exception 'At least one admin must keep the Team permission.';
  end if;
  perform public.admin_set_permissions_row(p_phone, p_permissions);
  perform public.log_admin_action('admin_permissions_changed', null, jsonb_build_object('phone', p_phone), before,
    (select public.admin_permissions_json(ap) from public.admin_permissions ap where ap.phone = p_phone));
end $$;
grant execute on function public.admin_set_permissions(text, jsonb) to authenticated;

create or replace function public.admin_remove_admin(p_phone text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_admin_permission('team');
  if p_phone = public.current_phone() then raise exception 'You cannot remove yourself.'; end if;
  if (select count(*) from public.platform_admins) <= 1 then raise exception 'At least one admin must stay.'; end if;
  if not exists (select 1 from public.admin_permissions where team and phone <> p_phone) then
    raise exception 'At least one admin must keep the Team permission.';
  end if;
  delete from public.platform_admins where phone = p_phone;
  if not found then raise exception 'Admin not found.'; end if;
  perform public.log_admin_action('admin_removed', null, jsonb_build_object('phone', p_phone));
end $$;
