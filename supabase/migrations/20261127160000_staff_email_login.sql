-- Staff (team members) log in with their email (Google or email + password) instead of a mobile number.
-- * library_staff.email: the login email, lowercase and trimmed, unique per library (the same email can be staff of
--   several libraries). library_staff.phone stays as a contact mobile only.
-- * library_staff.user_id: linked to the account on its first login (get_my_roles). Staff added before they ever
--   signed up are matched by email, so the role appears on their first login.
-- * Every access check (is_library_user, has_library_permission, roles, my_libraries, actor names) matches staff by
--   the linked account or the account's email, never by phone. Removing a staff row or a permission takes effect on
--   the next request.

-- ==================================================================== Columns
alter table public.library_staff
  add column email text,
  add column user_id uuid references auth.users (id) on delete set null,
  add column linked_at timestamptz;

-- Mobile is contact only now: no longer unique, no longer the login.
alter table public.library_staff drop constraint if exists library_staff_library_id_phone_key;
drop index if exists public.library_staff_phone_idx;

-- New and edited rows need an email (older phone-only rows stay until the owner adds the email).
alter table public.library_staff add constraint library_staff_email_required check (email is not null) not valid;
alter table public.library_staff add constraint library_staff_email_format
  check (email is null or email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$');
create unique index library_staff_email_unique on public.library_staff (library_id, email) where email is not null;
create index library_staff_email_idx on public.library_staff (email);
create index library_staff_user_idx on public.library_staff (user_id);

-- Email stored lowercase and trimmed; a changed email unlinks the old account.
create or replace function public.library_staff_normalize() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.email := nullif(lower(trim(coalesce(new.email, ''))), '');
  if tg_op = 'UPDATE' and new.email is distinct from old.email then
    new.user_id := null;
    new.linked_at := null;
  end if;
  if tg_op = 'INSERT' then
    new.user_id := null; -- linked by the server on the staff member's login, never by the client
    new.linked_at := null;
  end if;
  return new;
end $$;
create trigger library_staff_normalize before insert or update on public.library_staff
  for each row execute function public.library_staff_normalize();

-- Only the server links accounts: clients cannot write user_id / linked_at.
revoke insert, update on public.library_staff from authenticated;
grant insert (library_id, phone, name, email, can_add_members, can_edit_members, can_collect_fees, can_edit_fees,
  can_assign_seats, can_send_announcements, can_manage_expenses, can_view_insights, can_mark_attendance)
  on public.library_staff to authenticated;
grant update (phone, name, email, can_add_members, can_edit_members, can_collect_fees, can_edit_fees,
  can_assign_seats, can_send_announcements, can_manage_expenses, can_view_insights, can_mark_attendance)
  on public.library_staff to authenticated;

-- ==================================================================== Matching the signed-in account
-- True when the staff row belongs to the signed-in account (linked id, or the account's email).
create or replace function public.is_my_staff_row(s_user uuid, s_email text) returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and (s_user = auth.uid() or (s_email is not null and s_email = public.current_email())) $$;
revoke all on function public.is_my_staff_row(uuid, text) from public, anon;
grant execute on function public.is_my_staff_row(uuid, text) to authenticated;

create or replace function public.is_library_user(lib uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_library_owner(lib) or exists (
    select 1 from public.library_staff s
    where s.library_id = lib and public.is_my_staff_row(s.user_id, s.email)) $$;

create or replace function public.has_library_permission(lib uuid, perm text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_library_owner(lib) or exists (
    select 1 from public.library_staff s
    where s.library_id = lib and public.is_my_staff_row(s.user_id, s.email) and case perm
      when 'add_members' then s.can_add_members
      when 'edit_members' then s.can_edit_members
      when 'collect_fees' then s.can_collect_fees
      when 'edit_fees' then s.can_edit_fees
      when 'assign_seats' then s.can_assign_seats
      when 'send_announcements' then s.can_send_announcements
      when 'manage_expenses' then s.can_manage_expenses
      when 'view_insights' then s.can_view_insights
      when 'mark_attendance' then s.can_mark_attendance
      else false end) $$;

-- Name written in member history and activity: the profile name, else the staff record's name, else the email.
create or replace function public.actor_name() returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(trim(p.full_name), ''),
    (select s.name from public.library_staff s where public.is_my_staff_row(s.user_id, s.email) limit 1),
    p.email, '+' || p.phone, 'Unknown')
  from public.profiles p where p.id = auth.uid() $$;

-- Staff can read their own staff rows (all their libraries); owners and Administration read the library's team.
drop policy if exists staff_select on public.library_staff;
create policy staff_select on public.library_staff for select to authenticated
  using (public.is_library_owner(library_id) or public.is_my_staff_row(user_id, email) or public.is_platform_admin());

-- ==================================================================== Roles and libraries
-- Links the signed-in account to staff rows with its email (first login), then lists every role.
drop function if exists public.get_my_roles();
create function public.get_my_roles() returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  me text := public.current_email();
begin
  if auth.uid() is null then return '{}'::jsonb; end if;
  if me is not null then
    update public.library_staff set user_id = auth.uid(), linked_at = now()
    where email = me and user_id is null;
  end if;
  return jsonb_build_object(
    'is_admin', public.is_platform_admin(),
    'needs_mobile', (select mobile is null from public.profiles where id = auth.uid()),
    'email', me,
    'permissions', (select public.admin_permissions_json(ap)
      from public.admin_permissions ap join public.profiles p on p.email = ap.email where p.id = auth.uid()),
    'owned', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
        'suspended', l.suspended_at is not null) order by l.created_at)
      from public.libraries l where l.owner_id = auth.uid()), '[]'::jsonb),
    'staff', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'name', l.name,
        'suspended', l.suspended_at is not null) order by l.created_at)
      from public.library_staff s join public.libraries l on l.id = s.library_id
      where public.is_my_staff_row(s.user_id, s.email) and l.owner_id <> auth.uid()), '[]'::jsonb));
end $$;
revoke all on function public.get_my_roles() from public, anon;
grant execute on function public.get_my_roles() to authenticated;

drop function if exists public.my_libraries();
create function public.my_libraries()
returns table(id uuid, name text, address text, location text, is_trial boolean, access_until timestamptz,
  seat_limit integer, plan_name text, reminder_days_before integer, role text, permissions jsonb,
  created_at timestamptz, suspended_reason text, latitude double precision, longitude double precision,
  attendance_radius_m integer)
language sql stable security definer set search_path = '' as $$
  select l.id, l.name, l.address, l.location, l.is_trial, l.access_until, l.seat_limit, sp.name,
         l.reminder_days_before, 'owner', jsonb_build_object(
           'add_members', true, 'edit_members', true, 'collect_fees', true, 'edit_fees', true,
           'assign_seats', true, 'send_announcements', true, 'manage_expenses', true, 'view_insights', true,
           'mark_attendance', true),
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
           'mark_attendance', s.can_mark_attendance),
         l.created_at, case when l.suspended_at is not null then coalesce(l.suspended_reason, 'Suspended') end,
         l.latitude, l.longitude, l.attendance_radius_m
  from public.library_staff s
  join public.libraries l on l.id = s.library_id
  left join public.subscription_plans sp on sp.id = l.plan_id
  where public.is_my_staff_row(s.user_id, s.email) and l.owner_id <> auth.uid()
  order by created_at
$$;
revoke all on function public.my_libraries() from public, anon;
grant execute on function public.my_libraries() to authenticated;

-- Razorpay checkout prefill: the owner's saved mobile (Google / email accounts have no verified phone).
do $$ declare d text := pg_get_functiondef('public.create_subscription_order'::regproc); begin
  d := replace(d, $q$'phone', public.current_phone())$q$,
    $q$'phone', coalesce((select '91' || mobile from public.profiles where id = auth.uid()), public.current_phone()))$q$);
  execute d;
end $$;
