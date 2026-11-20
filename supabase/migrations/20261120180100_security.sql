-- EDOX Library: access helpers, Row Level Security and column privileges.
-- Every staff permission is checked here (and in the RPCs), not only in the app.

-- -------------------------------------------------------------------- Helpers
create or replace function public.today_ist() returns date
language sql stable set search_path = '' as $$ select (now() at time zone 'Asia/Kolkata')::date $$;

create or replace function public.current_phone() returns text
language sql stable security definer set search_path = '' as $$
  select phone from public.profiles where id = auth.uid() $$;

create or replace function public.is_platform_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.platform_admins pa join public.profiles p on p.phone = pa.phone
    where p.id = auth.uid()) $$;

create or replace function public.is_library_owner(lib uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.libraries where id = lib and owner_id = auth.uid()) $$;

create or replace function public.is_library_user(lib uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_library_owner(lib) or exists (
    select 1 from public.library_staff s join public.profiles p on p.phone = s.phone
    where p.id = auth.uid() and s.library_id = lib) $$;

create or replace function public.has_library_permission(lib uuid, perm text) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_library_owner(lib) or exists (
    select 1 from public.library_staff s join public.profiles p on p.phone = s.phone
    where p.id = auth.uid() and s.library_id = lib and case perm
      when 'add_members' then s.can_add_members
      when 'edit_members' then s.can_edit_members
      when 'collect_fees' then s.can_collect_fees
      when 'edit_fees' then s.can_edit_fees
      when 'assign_seats' then s.can_assign_seats
      when 'send_announcements' then s.can_send_announcements
      when 'manage_expenses' then s.can_manage_expenses
      when 'view_insights' then s.can_view_insights
      else false end) $$;

create or replace function public.library_is_active(lib uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.libraries where id = lib and access_until > now()) $$;

-- Owner, staff and the Administration (read-only support view) can read a library's data.
create or replace function public.can_read_library(lib uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_library_user(lib) or public.is_platform_admin() $$;

-- Writes need an active subscription and the owner (perm null) or a staff permission.
create or replace function public.can_write_library(lib uuid, perm text default null) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.library_is_active(lib)
     and case when perm is null then public.is_library_owner(lib) else public.has_library_permission(lib, perm) end $$;

-- Name shown in member history ("collected by").
create or replace function public.actor_name() returns text
language sql stable security definer set search_path = '' as $$
  select coalesce(nullif(trim(p.full_name), ''), s.name, '+' || p.phone, 'Unknown')
  from public.profiles p
  left join public.library_staff s on s.phone = p.phone
  where p.id = auth.uid() limit 1 $$;

-- Two slots overlap (slots may cross midnight, e.g. 22:00 - 06:00).
create or replace function public.slots_overlap(a1 time, a2 time, b1 time, b2 time) returns boolean
language plpgsql immutable set search_path = '' as $$
declare
  s1 int := (extract(epoch from a1) / 60)::int;
  e1 int := (extract(epoch from a2) / 60)::int;
  s2 int := (extract(epoch from b1) / 60)::int;
  e2 int := (extract(epoch from b2) / 60)::int;
begin
  if e1 <= s1 then e1 := e1 + 1440; end if;
  if e2 <= s2 then e2 := e2 + 1440; end if;
  return (s1 < e2 and s2 < e1)
      or (s1 + 1440 < e2 and s2 < e1 + 1440)
      or (s1 < e2 + 1440 and s2 + 1440 < e1);
end $$;

-- -------------------------------------------------------------------- Triggers
-- A seat can't be given to two members whose slots overlap, nor while under maintenance.
create or replace function public.check_member_seat() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  seat public.seats;
begin
  if new.deleted_at is not null or new.seat_id is null then return new; end if;
  if new.slot_id is null then raise exception 'Choose a slot before assigning a seat.'; end if;
  select * into seat from public.seats where id = new.seat_id for update;
  if seat.id is null or seat.library_id <> new.library_id or seat.deleted_at is not null then
    raise exception 'This seat does not exist.';
  end if;
  if seat.under_maintenance and (tg_op = 'INSERT' or old.seat_id is distinct from new.seat_id) then
    raise exception 'Seat % is under maintenance.', seat.label;
  end if;
  if exists (
    select 1 from public.members m
    join public.slots a on a.id = m.slot_id
    join public.slots b on b.id = new.slot_id
    where m.seat_id = new.seat_id and m.id <> new.id and m.deleted_at is null
      and public.slots_overlap(a.start_time, a.end_time, b.start_time, b.end_time)) then
    raise exception 'Seat % is already taken in an overlapping slot.', seat.label;
  end if;
  return new;
end $$;

create trigger members_check_seat before insert or update of seat_id, slot_id, deleted_at on public.members
  for each row execute function public.check_member_seat();

-- Direct edits (personal details, locker) go into the member history.
create or replace function public.log_member_edit() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.updated_at := now();
  if new.locker_id is distinct from old.locker_id then
    insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
    values (new.library_id, new.id, 'locker_changed', jsonb_build_object(
      'from', (select label from public.lockers where id = old.locker_id),
      'to', (select label from public.lockers where id = new.locker_id)), auth.uid(), public.actor_name());
  end if;
  if (new.full_name, new.mobile, new.gender, new.alt_mobile, new.email, new.address, new.aadhaar, new.notes)
     is distinct from
     (old.full_name, old.mobile, old.gender, old.alt_mobile, old.email, old.address, old.aadhaar, old.notes) then
    insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
    values (new.library_id, new.id, 'details_edited', '{}'::jsonb, auth.uid(), public.actor_name());
  end if;
  return new;
end $$;

create trigger members_log_edit before update of full_name, mobile, gender, alt_mobile, email, address, aadhaar,
  notes, locker_id on public.members for each row execute function public.log_member_edit();

-- Slots: no exact duplicates; timings of a slot that has members can't change.
create or replace function public.check_slot() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.slots s where s.library_id = new.library_id and s.id <> new.id
             and s.start_time = new.start_time and s.end_time = new.end_time) then
    raise exception 'A slot with the same timings already exists.';
  end if;
  if tg_op = 'UPDATE' and (old.start_time, old.end_time) is distinct from (new.start_time, new.end_time)
     and exists (select 1 from public.members m where m.slot_id = new.id and m.deleted_at is null) then
    raise exception 'This slot has members. Create a new slot instead of changing its timings.';
  end if;
  return new;
end $$;

create trigger slots_check before insert or update on public.slots
  for each row execute function public.check_slot();

-- -------------------------------------------------------------------- Row Level Security
alter table public.profiles enable row level security;
alter table public.platform_admins enable row level security;
alter table public.subscription_plans enable row level security;
alter table public.libraries enable row level security;
alter table public.library_staff enable row level security;
alter table public.slots enable row level security;
alter table public.seats enable row level security;
alter table public.lockers enable row level security;
alter table public.members enable row level security;
alter table public.payments enable row level security;
alter table public.member_events enable row level security;
alter table public.expense_categories enable row level security;
alter table public.expenses enable row level security;
alter table public.salary_staff enable row level security;
alter table public.announcements enable row level security;
alter table public.notifications enable row level security;
alter table public.support_messages enable row level security;
alter table public.platform_payments enable row level security;
alter table public.app_settings enable row level security;
-- platform_admins has no policies on purpose: only the dashboard (service role) can read or edit it.

create policy profiles_select on public.profiles for select to authenticated
  using (id = (select auth.uid()) or public.is_platform_admin());
create policy profiles_update on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

create policy plans_select on public.subscription_plans for select to authenticated
  using (is_active or public.is_platform_admin());
create policy plans_insert on public.subscription_plans for insert to authenticated with check (public.is_platform_admin());
create policy plans_update on public.subscription_plans for update to authenticated
  using (public.is_platform_admin()) with check (public.is_platform_admin());
create policy plans_delete on public.subscription_plans for delete to authenticated using (public.is_platform_admin());

create policy libraries_select on public.libraries for select to authenticated using (public.can_read_library(id));
create policy libraries_update on public.libraries for update to authenticated
  using (public.is_library_owner(id)) with check (public.is_library_owner(id));

create policy staff_select on public.library_staff for select to authenticated
  using (public.is_library_owner(library_id) or phone = public.current_phone() or public.is_platform_admin());
create policy staff_insert on public.library_staff for insert to authenticated with check (public.can_write_library(library_id));
create policy staff_update on public.library_staff for update to authenticated
  using (public.can_write_library(library_id)) with check (public.can_write_library(library_id));
create policy staff_delete on public.library_staff for delete to authenticated using (public.can_write_library(library_id));

create policy slots_select on public.slots for select to authenticated using (public.can_read_library(library_id));
create policy slots_insert on public.slots for insert to authenticated with check (public.can_write_library(library_id));
create policy slots_update on public.slots for update to authenticated
  using (public.can_write_library(library_id)) with check (public.can_write_library(library_id));
create policy slots_delete on public.slots for delete to authenticated using (public.can_write_library(library_id));

create policy seats_select on public.seats for select to authenticated using (public.can_read_library(library_id));
create policy seats_update on public.seats for update to authenticated
  using (public.can_write_library(library_id)) with check (public.can_write_library(library_id));

create policy lockers_select on public.lockers for select to authenticated using (public.can_read_library(library_id));
create policy lockers_insert on public.lockers for insert to authenticated with check (public.can_write_library(library_id));
create policy lockers_update on public.lockers for update to authenticated
  using (public.can_write_library(library_id)) with check (public.can_write_library(library_id));
create policy lockers_delete on public.lockers for delete to authenticated using (public.can_write_library(library_id));

create policy members_select on public.members for select to authenticated using (public.can_read_library(library_id));
create policy members_update on public.members for update to authenticated
  using (deleted_at is null and public.can_write_library(library_id, 'edit_members'))
  with check (public.can_write_library(library_id, 'edit_members'));

create policy payments_select on public.payments for select to authenticated
  using (public.has_library_permission(library_id, 'collect_fees')
      or public.has_library_permission(library_id, 'view_insights') or public.is_platform_admin());

create policy member_events_select on public.member_events for select to authenticated
  using (public.can_read_library(library_id));

create policy expense_categories_select on public.expense_categories for select to authenticated
  using (public.has_library_permission(library_id, 'manage_expenses') or public.is_platform_admin());
create policy expense_categories_insert on public.expense_categories for insert to authenticated
  with check (public.can_write_library(library_id, 'manage_expenses'));
create policy expense_categories_delete on public.expense_categories for delete to authenticated
  using (public.can_write_library(library_id, 'manage_expenses'));

create policy expenses_select on public.expenses for select to authenticated
  using (public.has_library_permission(library_id, 'manage_expenses')
      or public.has_library_permission(library_id, 'view_insights') or public.is_platform_admin());
create policy expenses_insert on public.expenses for insert to authenticated
  with check (public.can_write_library(library_id, 'manage_expenses'));
create policy expenses_update on public.expenses for update to authenticated
  using (public.can_write_library(library_id, 'manage_expenses'))
  with check (public.can_write_library(library_id, 'manage_expenses'));
create policy expenses_delete on public.expenses for delete to authenticated
  using (public.can_write_library(library_id, 'manage_expenses'));

create policy salary_staff_select on public.salary_staff for select to authenticated
  using (public.has_library_permission(library_id, 'manage_expenses') or public.is_platform_admin());
create policy salary_staff_insert on public.salary_staff for insert to authenticated
  with check (public.can_write_library(library_id, 'manage_expenses'));
create policy salary_staff_update on public.salary_staff for update to authenticated
  using (public.can_write_library(library_id, 'manage_expenses'))
  with check (public.can_write_library(library_id, 'manage_expenses'));
create policy salary_staff_delete on public.salary_staff for delete to authenticated
  using (public.can_write_library(library_id, 'manage_expenses'));

create policy announcements_select on public.announcements for select to authenticated
  using (public.can_read_library(library_id));
create policy announcements_insert on public.announcements for insert to authenticated
  with check (sent_by = (select auth.uid()) and public.can_write_library(library_id, 'send_announcements'));

create policy notifications_select on public.notifications for select to authenticated
  using (user_id = (select auth.uid()));
create policy notifications_update on public.notifications for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

create policy support_select on public.support_messages for select to authenticated
  using (public.can_read_library(library_id));
create policy support_insert on public.support_messages for insert to authenticated
  with check (user_id = (select auth.uid()) and public.is_library_user(library_id));

create policy platform_payments_select on public.platform_payments for select to authenticated
  using (public.is_library_owner(library_id) or public.is_platform_admin());

create policy app_settings_select on public.app_settings for select to authenticated using (public.is_platform_admin());
create policy app_settings_update on public.app_settings for update to authenticated
  using (public.is_platform_admin()) with check (public.is_platform_admin());

-- -------------------------------------------------------------------- Privileges
-- Nothing is open to signed-out visitors.
revoke all on all tables in schema public from anon;

-- Tables changed only through the RPCs (or the service role), or only in some columns.
revoke insert, update, delete on public.profiles from authenticated;
grant update (full_name) on public.profiles to authenticated;
revoke insert, update, delete on public.platform_admins from authenticated;
revoke insert, update, delete on public.libraries from authenticated;
grant update (name, address, location, latitude, longitude, reminder_days_before) on public.libraries to authenticated;
revoke insert, update, delete on public.seats from authenticated;
grant update (under_maintenance) on public.seats to authenticated;
revoke insert, update, delete on public.members from authenticated;
grant update (full_name, mobile, gender, alt_mobile, email, address, aadhaar, notes, locker_id) on public.members to authenticated;
revoke insert, update, delete on public.payments, public.member_events, public.platform_payments from authenticated;
revoke insert, update, delete on public.notifications from authenticated;
grant update (read_at) on public.notifications to authenticated;
revoke update, delete on public.support_messages, public.announcements from authenticated;
revoke insert, delete on public.app_settings from authenticated;
revoke update on public.app_settings from authenticated;
grant update (value, updated_at) on public.app_settings to authenticated;
