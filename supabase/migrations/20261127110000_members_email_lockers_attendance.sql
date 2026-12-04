-- Members: email required (lowercase, unique per library); lockers remember when they were assigned;
-- attendance (signed library QR, server-side checks, manual marking with a new staff permission).

-- ==================================================================== Member email
update public.members set email = nullif(lower(trim(email)), '') where email is not null;
create unique index members_email_unique on public.members (library_id, email)
  where deleted_at is null and personal_data_removed_at is null and email is not null;

-- Stored lowercase; required for new members and cannot be cleared (older members get one when next edited).
create or replace function public.check_member_email() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.email := nullif(lower(trim(coalesce(new.email, ''))), '');
  if new.personal_data_removed_at is null and new.email is null
     and (tg_op = 'INSERT' or old.email is not null) then
    raise exception 'EMAIL_REQUIRED: Enter the member''s email (Gmail).';
  end if;
  return new;
end $$;
create trigger members_check_email before insert or update of email on public.members
  for each row execute function public.check_member_email();

-- ==================================================================== Locker assignment date
alter table public.members add column locker_assigned_at timestamptz;
update public.members set locker_assigned_at = coalesce(updated_at, created_at) where locker_id is not null;

create or replace function public.stamp_locker_assigned() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.locker_id is distinct from old.locker_id then
    new.locker_assigned_at := case when new.locker_id is null then null else now() end;
  end if;
  return new;
end $$;
create trigger members_stamp_locker before insert or update of locker_id on public.members
  for each row execute function public.stamp_locker_assigned();

-- ==================================================================== Staff permission: Mark attendance
alter table public.library_staff add column can_mark_attendance boolean not null default false;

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
      when 'mark_attendance' then s.can_mark_attendance
      else false end) $$;

do $$
declare
  def text;
begin
  select pg_get_functiondef('public.my_libraries'::regproc) into def;
  def := replace(def, '''view_insights'', true)', '''view_insights'', true, ''mark_attendance'', true)');
  def := replace(def, '''view_insights'', s.can_view_insights)',
                 '''view_insights'', s.can_view_insights, ''mark_attendance'', s.can_mark_attendance)');
  execute def;
end $$;

-- ==================================================================== Attendance settings per library
alter table public.libraries add column attendance_radius_m integer not null default 50
  check (attendance_radius_m in (25, 50, 100));

-- Secrets only the database reads (never exposed: RLS on, no grants).
create table public.edox_secrets (key text primary key, value text not null);
alter table public.edox_secrets enable row level security;
revoke all on public.edox_secrets from anon, authenticated;
insert into public.edox_secrets (key, value) values ('attendance_qr_secret', encode(extensions.gen_random_bytes(32), 'hex'));

-- The library's current QR. The QR text is "EDOXATT1.<token id>.<HMAC signature>": no raw ids, and a changed
-- or invented token fails the signature check.
create table public.attendance_qr (
  library_id uuid primary key references public.libraries (id) on delete cascade,
  token_id text not null unique,
  version integer not null default 1,
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles (id) on delete set null
);
alter table public.attendance_qr enable row level security;
revoke all on public.attendance_qr from anon, authenticated;

create or replace function public.attendance_qr_code(p_token text) returns text
language sql stable security definer set search_path = '' as $$
  select 'EDOXATT1.' || p_token || '.' || left(encode(extensions.hmac(p_token,
    (select value from public.edox_secrets where key = 'attendance_qr_secret'), 'sha256'), 'hex'), 32) $$;
revoke execute on function public.attendance_qr_code(text) from public, anon, authenticated;

-- The library of a scanned code, or null when the code is invented, changed or replaced by a newer QR.
create or replace function public.attendance_library_for_code(p_code text) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
  parts text[] := string_to_array(coalesce(p_code, ''), '.');
begin
  if array_length(parts, 1) <> 3 or parts[1] <> 'EDOXATT1' then return null; end if;
  if public.attendance_qr_code(parts[2]) <> p_code then return null; end if;
  return (select library_id from public.attendance_qr where token_id = parts[2]);
end $$;
revoke execute on function public.attendance_library_for_code(text) from public, anon, authenticated;

-- Owner: the library's QR (made on first use).
create or replace function public.get_attendance_qr(p_library uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  q public.attendance_qr;
begin
  if not public.is_library_owner(p_library) then
    raise exception 'Only the library owner can see the attendance QR.' using errcode = '42501';
  end if;
  select * into q from public.attendance_qr where library_id = p_library;
  if q.library_id is null then
    insert into public.attendance_qr (library_id, token_id, created_by)
    values (p_library, encode(extensions.gen_random_bytes(16), 'hex'), auth.uid()) returning * into q;
  end if;
  return jsonb_build_object('code', public.attendance_qr_code(q.token_id), 'version', q.version,
    'created_at', q.created_at);
end $$;
grant execute on function public.get_attendance_qr(uuid) to authenticated;

-- Owner: a new QR; the old one stops working at once.
create or replace function public.regenerate_attendance_qr(p_library uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  q public.attendance_qr;
begin
  if not public.is_library_owner(p_library) then
    raise exception 'Only the library owner can regenerate the attendance QR.' using errcode = '42501';
  end if;
  insert into public.attendance_qr (library_id, token_id, created_by)
  values (p_library, encode(extensions.gen_random_bytes(16), 'hex'), auth.uid())
  on conflict (library_id) do update set token_id = excluded.token_id, version = public.attendance_qr.version + 1,
    created_at = now(), created_by = auth.uid()
  returning * into q;
  insert into public.notifications (user_id, library_id, kind, title, body)
  values (auth.uid(), p_library, 'system', 'Attendance QR regenerated',
    'The new QR is active. The old QR no longer works: replace the printed one at the gate.');
  return jsonb_build_object('code', public.attendance_qr_code(q.token_id), 'version', q.version,
    'created_at', q.created_at);
end $$;
grant execute on function public.regenerate_attendance_qr(uuid) to authenticated;

create or replace function public.set_attendance_radius(p_library uuid, p_radius integer) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_library_owner(p_library) then
    raise exception 'Only the library owner can change the attendance radius.' using errcode = '42501';
  end if;
  if p_radius not in (25, 50, 100) then raise exception 'Choose 25, 50 or 100 metres.'; end if;
  update public.libraries set attendance_radius_m = p_radius where id = p_library;
end $$;
grant execute on function public.set_attendance_radius(uuid, integer) to authenticated;

-- ==================================================================== Attendance records
create table public.attendance (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null references public.libraries (id) on delete cascade,
  member_id uuid not null references public.members (id) on delete cascade,
  day date not null,
  check_in_at timestamptz not null default now(),
  check_out_at timestamptz,
  source text not null check (source in ('qr', 'manual', 'biometric')),
  marked_by uuid references public.profiles (id) on delete set null,
  device_id text,
  latitude double precision,
  longitude double precision,
  accuracy_m double precision,
  distance_m double precision,
  created_at timestamptz not null default now(),
  check (check_out_at is null or check_out_at >= check_in_at)
);
create index attendance_library_day_idx on public.attendance (library_id, day);
create index attendance_member_day_idx on public.attendance (member_id, day);
alter table public.attendance enable row level security;
revoke all on public.attendance from anon, authenticated;
grant select on public.attendance to authenticated;
create policy attendance_select on public.attendance for select to authenticated
  using (public.can_read_library(library_id));

-- One phone per member for QR attendance; a new phone needs the library to reset it.
create table public.member_attendance_devices (
  member_id uuid primary key references public.members (id) on delete cascade,
  library_id uuid not null references public.libraries (id) on delete cascade,
  device_id text not null,
  device_info jsonb not null default '{}'::jsonb,
  bound_at timestamptz not null default now()
);
alter table public.member_attendance_devices enable row level security;
revoke all on public.member_attendance_devices from anon, authenticated;
grant select on public.member_attendance_devices to authenticated;
create policy member_attendance_devices_select on public.member_attendance_devices for select to authenticated
  using (public.can_read_library(library_id));

-- Replayed requests are refused (a nonce can be used once).
create table public.attendance_nonces (
  nonce text primary key,
  created_at timestamptz not null default now()
);
alter table public.attendance_nonces enable row level security;
revoke all on public.attendance_nonces from anon, authenticated;

-- Check in, or check out the open visit of today (India date). Returns 'check_in' or 'check_out'.
create or replace function public.toggle_attendance(p_library uuid, p_member uuid, p_source text, p_by uuid,
  p_device text default null, p_lat double precision default null, p_lng double precision default null,
  p_accuracy double precision default null, p_distance double precision default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  today date := (now() at time zone 'Asia/Kolkata')::date;
  open_row public.attendance;
begin
  perform pg_advisory_xact_lock(hashtext('attendance:' || p_member::text));
  select * into open_row from public.attendance
  where member_id = p_member and day = today and check_out_at is null
  order by check_in_at desc limit 1;
  if open_row.id is not null then
    update public.attendance set check_out_at = now() where id = open_row.id;
    return jsonb_build_object('action', 'check_out', 'at', now(), 'check_in_at', open_row.check_in_at);
  end if;
  insert into public.attendance (library_id, member_id, day, source, marked_by, device_id, latitude, longitude,
    accuracy_m, distance_m)
  values (p_library, p_member, today, p_source, p_by, p_device, p_lat, p_lng, p_accuracy, p_distance);
  return jsonb_build_object('action', 'check_in', 'at', now());
end $$;
revoke execute on function public.toggle_attendance(uuid, uuid, text, uuid, text, double precision, double precision,
  double precision, double precision) from public, anon, authenticated;

-- QR scan from the EDOX student app (called by the attendance_scan Edge Function after it checked the API key,
-- mock location, accuracy and distance). Raises "CODE: message" for each refusal.
create or replace function public.record_qr_attendance(p_code text, p_email text, p_device_id text,
  p_device_info jsonb, p_lat double precision, p_lng double precision, p_accuracy double precision,
  p_distance double precision, p_nonce text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  lib public.libraries;
  m public.members;
  bound public.member_attendance_devices;
  today date := (now() at time zone 'Asia/Kolkata')::date;
  result jsonb;
begin
  if p_nonce is null or length(p_nonce) < 16 then raise exception 'BAD_REQUEST: Missing request id.'; end if;
  insert into public.attendance_nonces (nonce) values (p_nonce) on conflict do nothing;
  if not found then raise exception 'REPLAY: This request was already used.'; end if;

  select * into lib from public.libraries where id = public.attendance_library_for_code(p_code);
  if lib.id is null then raise exception 'INVALID_QR: This QR is not valid. Scan the QR at the library gate.'; end if;
  if lib.suspended_at is not null or not public.library_is_active(lib.id) then
    raise exception 'LIBRARY_INACTIVE: This library is not active right now.';
  end if;
  if p_distance is null or p_distance > lib.attendance_radius_m then
    raise exception 'OUT_OF_RANGE: You are not at the library.';
  end if;

  select * into m from public.members
  where library_id = lib.id and email = lower(trim(p_email)) and deleted_at is null and personal_data_removed_at is null;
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

  result := public.toggle_attendance(lib.id, m.id, 'qr', null, p_device_id, p_lat, p_lng, p_accuracy, p_distance);
  return result || jsonb_build_object('member_name', m.full_name, 'library_name', lib.name);
end $$;
revoke execute on function public.record_qr_attendance(text, text, text, jsonb, double precision, double precision,
  double precision, double precision, text) from public, anon, authenticated;

-- Where a scanned code's library is (for the distance check in the Edge Function). Null for an invalid code.
create or replace function public.attendance_location_for_code(p_code text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('library_id', l.id, 'latitude', l.latitude, 'longitude', l.longitude,
    'radius_m', l.attendance_radius_m)
  from public.libraries l where l.id = public.attendance_library_for_code(p_code) $$;
revoke execute on function public.attendance_location_for_code(text) from public, anon, authenticated;

-- Owner, or staff with "Mark attendance": check a member in or out by hand (phone not working ...). Logged in
-- the member's history.
create or replace function public.mark_attendance_manual(p_member uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  m public.members;
  result jsonb;
begin
  select * into m from public.members where id = p_member and deleted_at is null;
  if m.id is null then raise exception 'Member not found.'; end if;
  if not public.can_write_library(m.library_id, 'mark_attendance') then
    raise exception 'You do not have permission to mark attendance.' using errcode = '42501';
  end if;
  result := public.toggle_attendance(m.library_id, m.id, 'manual', auth.uid());
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (m.library_id, m.id, 'attendance_manual',
    jsonb_build_object('action', result ->> 'action', 'at', result ->> 'at'), auth.uid(),
    coalesce((select nullif(trim(full_name), '') from public.profiles where id = auth.uid()), 'Staff'));
  return result;
end $$;
grant execute on function public.mark_attendance_manual(uuid) to authenticated;

-- Owner or staff who can edit members: let a member register a new phone for attendance.
create or replace function public.reset_attendance_device(p_member uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  lib uuid := (select library_id from public.members where id = p_member);
begin
  if lib is null or not public.can_write_library(lib, 'edit_members') then
    raise exception 'You do not have permission to reset the phone.' using errcode = '42501';
  end if;
  delete from public.member_attendance_devices where member_id = p_member;
  insert into public.member_events (library_id, member_id, kind, details, actor_id, actor_name)
  values (lib, p_member, 'attendance_device_reset', '{}'::jsonb, auth.uid(),
    coalesce((select nullif(trim(full_name), '') from public.profiles where id = auth.uid()), 'Staff'));
end $$;
grant execute on function public.reset_attendance_device(uuid) to authenticated;

-- EDOX student app (separate project): the libraries where an email is a member, for showing memberships.
create or replace function public.memberships_for_email(p_email text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'library_id', l.id, 'library_name', l.name, 'member_id', m.id, 'member_name', m.full_name,
    'valid_until', (select max(ms.end_date) from public.member_shifts ms where ms.member_id = m.id),
    'active', exists (select 1 from public.member_shifts ms where ms.member_id = m.id
      and ms.start_date <= (now() at time zone 'Asia/Kolkata')::date
      and ms.end_date >= (now() at time zone 'Asia/Kolkata')::date))), '[]'::jsonb)
  from public.members m join public.libraries l on l.id = m.library_id
  where m.email = lower(trim(p_email)) and m.deleted_at is null and m.personal_data_removed_at is null $$;
revoke execute on function public.memberships_for_email(text) from public, anon, authenticated;

-- Old nonces are not needed after a day.
create or replace function public.purge_old_records() returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.notifications where created_at < now() - interval '3 months';
  update public.subscription_orders set status = 'cancelled'
  where status = 'created' and created_at < now() - interval '2 days';
  delete from public.web_handoff_tokens where created_at < now() - interval '1 day';
  delete from public.attendance_nonces where created_at < now() - interval '1 day';
end $$;
