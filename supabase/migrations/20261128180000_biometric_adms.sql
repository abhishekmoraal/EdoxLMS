-- Biometric machines: eSSL / ZKTeco over ADMS ("cloud server" push protocol). Replaces the setup-only placeholder.
--
-- The machine calls EDOX over the internet (through a small relay, see docs/SETUP.md section 12) to upload punches
-- and fingerprints and to fetch commands. EDOX then:
-- * records each punch as attendance (check in / check out at the punch time), when "Record attendance" is on;
-- * keeps each member on the machine while their plan is paid (latest shift end date + grace days). When it ends and
--   "Block on expiry" is on, the member is removed from the machine; a payment or renewal puts them back with their
--   fingerprints (EDOX keeps the templates the machine uploads) on the machine's next contact.
-- Everything is per library and optional. Members are linked by their ID on the machine (members.biometric_user_id).
--
-- The ADMS protocol has no password: a machine is known only by its serial number. Unknown serial numbers get
-- nothing. Fingerprint templates are kept in a private table no app or API user can read, never in backups.

-- ==================================================================== Device settings and state
alter table public.biometric_devices
  add column block_on_expiry boolean not null default true,
  add column grace_days int not null default 0 check (grace_days between 0 and 30),
  add column record_attendance boolean not null default true,
  add column enabled_at timestamptz,
  add column last_seen_at timestamptz,
  add column firmware text,
  add column att_stamp text,
  add column op_stamp text,
  add column last_error text;
update public.biometric_devices set enabled_at = updated_at where enabled;
create unique index biometric_devices_serial_unique on public.biometric_devices (upper(serial_number))
  where enabled and serial_number is not null;

-- Online = the machine called in the last 3 minutes (it calls every minute).
create or replace function public.biometric_device_status(p_last_seen timestamptz) returns text
language sql stable set search_path = '' as $$
  select case when p_last_seen is null then 'not_connected'
              when p_last_seen > now() - interval '3 minutes' then 'online'
              else 'offline' end $$;

insert into public.app_settings (key, value) values ('biometric_server_address', ''), ('biometric_server_port', '80')
on conflict (key) do nothing;

-- ==================================================================== Members
alter table public.members
  add column biometric_on_machine boolean not null default false,
  add column biometric_synced_at timestamptz;
update public.members set biometric_user_id = null where biometric_user_id !~ '^[0-9]{1,9}$';
alter table public.members add constraint members_biometric_user_id_check
  check (biometric_user_id ~ '^[0-9]{1,9}$');
create unique index members_biometric_id_unique on public.members (library_id, biometric_user_id)
  where biometric_user_id is not null and deleted_at is null;

-- ==================================================================== Private tables (Edge Function / functions only)
-- What the machine uploaded per machine ID: its user record (kind USERINFO) and templates (FINGERTMP, FACE,
-- BIODATA), each in the machine's own "Key=value<TAB>..." form, so it can be sent back unchanged.
create table public.biometric_templates (
  id bigint generated always as identity primary key,
  library_id uuid not null references public.libraries (id) on delete cascade,
  pin text not null,
  kind text not null check (kind in ('USERINFO', 'FINGERTMP', 'FACE', 'BIODATA')),
  slot text not null,
  data text not null,
  updated_at timestamptz not null default now(),
  unique (library_id, pin, kind, slot)
);

-- Commands waiting for the machine (sent when it next asks), and their results.
create table public.biometric_commands (
  id bigint generated always as identity primary key,
  device_id uuid not null references public.biometric_devices (id) on delete cascade,
  member_id uuid references public.members (id) on delete set null,
  command text not null,
  status text not null default 'pending' check (status in ('pending', 'sent', 'done', 'failed')),
  return_code int,
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  done_at timestamptz
);
create index biometric_commands_queue_idx on public.biometric_commands (device_id, status, id);

-- Every punch the machine uploaded (a machine re-sends logs; the unique key drops repeats).
create table public.biometric_punches (
  id bigint generated always as identity primary key,
  device_id uuid not null references public.biometric_devices (id) on delete cascade,
  library_id uuid not null references public.libraries (id) on delete cascade,
  pin text not null,
  punched_at timestamptz not null,
  member_id uuid references public.members (id) on delete set null,
  created_at timestamptz not null default now(),
  unique (device_id, pin, punched_at)
);
create index biometric_punches_library_idx on public.biometric_punches (library_id, punched_at desc);

alter table public.biometric_templates enable row level security;
alter table public.biometric_commands enable row level security;
alter table public.biometric_punches enable row level security;
revoke all on public.biometric_templates, public.biometric_commands, public.biometric_punches from anon, authenticated;

-- ==================================================================== Access rules
-- The last day the member may use the machine: latest shift end + the library's grace days (null = no plan).
create or replace function public.biometric_access_until(p_member uuid) returns date
language sql stable security definer set search_path = '' as $$
  select max(ms.end_date) + coalesce(max(d.grace_days), 0)
  from public.member_shifts ms
  join public.members m on m.id = ms.member_id
  left join public.biometric_devices d on d.library_id = m.library_id
  where ms.member_id = p_member $$;
revoke all on function public.biometric_access_until(uuid) from public, anon;
grant execute on function public.biometric_access_until(uuid) to authenticated;

-- A name the machine accepts (letters, digits, space, dot, dash; at most 24 characters).
create or replace function public.biometric_name(p_name text) returns text
language sql immutable set search_path = '' as $$
  select left(trim(regexp_replace(coalesce(p_name, ''), '[^A-Za-z0-9 .-]', '', 'g')), 24) $$;

-- Puts the member on the machine or takes them off, by queueing commands. Returns what it did.
create or replace function public.biometric_sync_member(p_member uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare
  m public.members;
  d public.biometric_devices;
  v_until date;
  today date := (now() at time zone 'Asia/Kolkata')::date;
  want boolean;
  stored text;
  t record;
begin
  select * into m from public.members where id = p_member;
  if m.id is null or m.biometric_user_id is null then return 'no_id'; end if;
  select * into d from public.biometric_devices where library_id = m.library_id and enabled;
  if d.id is null then return 'no_machine'; end if;
  perform pg_advisory_xact_lock(hashtext('biometric:' || m.id::text));
  v_until := public.biometric_access_until(m.id);
  want := m.deleted_at is null and m.personal_data_removed_at is null
          and (not d.block_on_expiry or (v_until is not null and v_until >= today));

  if want and not m.biometric_on_machine then
    delete from public.biometric_commands where member_id = m.id and status = 'pending';
    -- The machine's own user record when it has one (keeps its card, password and name), else a new user.
    select data into stored from public.biometric_templates
    where library_id = m.library_id and pin = m.biometric_user_id and kind = 'USERINFO' limit 1;
    insert into public.biometric_commands (device_id, member_id, command)
    values (d.id, m.id, 'DATA UPDATE USERINFO ' || coalesce(stored,
      format(E'PIN=%s\tName=%s\tPri=0', m.biometric_user_id, public.biometric_name(m.full_name))));
    for t in select kind, data from public.biometric_templates
             where library_id = m.library_id and pin = m.biometric_user_id and kind <> 'USERINFO' order by id loop
      insert into public.biometric_commands (device_id, member_id, command)
      values (d.id, m.id, format('DATA UPDATE %s %s', t.kind, t.data));
    end loop;
    update public.members set biometric_on_machine = true, biometric_synced_at = now() where id = m.id;
    return 'added';
  elsif not want and m.biometric_on_machine then
    delete from public.biometric_commands where member_id = m.id and status = 'pending';
    insert into public.biometric_commands (device_id, member_id, command)
    values (d.id, m.id, 'DATA DELETE USERINFO PIN=' || m.biometric_user_id);
    update public.members set biometric_on_machine = false, biometric_synced_at = now() where id = m.id;
    return 'removed';
  end if;
  return 'unchanged';
end $$;
revoke all on function public.biometric_sync_member(uuid) from public, anon, authenticated;

-- A fee payment, renewal or shift change: the machine follows the new end date.
create or replace function public.biometric_after_shift_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.biometric_devices where library_id = new.library_id and enabled) then
    perform public.biometric_sync_member(new.member_id);
  end if;
  return new;
end $$;
revoke all on function public.biometric_after_shift_change() from public, anon, authenticated;
create trigger member_shifts_biometric after insert or update of start_date, end_date on public.member_shifts
  for each row execute function public.biometric_after_shift_change();

-- Moved to the Bin, restored, or personal data removed: off / back on the machine. Removed personal data also
-- removes the member's fingerprints from EDOX.
create or replace function public.biometric_after_member_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.biometric_user_id is not null
     and exists (select 1 from public.biometric_devices where library_id = new.library_id and enabled) then
    perform public.biometric_sync_member(new.id);
  end if;
  if new.personal_data_removed_at is not null and old.personal_data_removed_at is null
     and new.biometric_user_id is not null then
    delete from public.biometric_templates where library_id = new.library_id and pin = new.biometric_user_id;
    update public.members set biometric_user_id = null where id = new.id;
  end if;
  return new;
end $$;
revoke all on function public.biometric_after_member_change() from public, anon, authenticated;
create trigger members_biometric after update of deleted_at, personal_data_removed_at on public.members
  for each row execute function public.biometric_after_member_change();

-- Hourly: plans that ended take members off the machine; old commands and punches are cleaned up.
create or replace function public.run_biometric_jobs() returns integer
language plpgsql security definer set search_path = '' as $$
declare
  r record;
  n int := 0;
  today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  for r in select m.id from public.members m
           join public.biometric_devices d on d.library_id = m.library_id and d.enabled and d.block_on_expiry
           where m.biometric_on_machine and m.deleted_at is null
             and coalesce(public.biometric_access_until(m.id), date '1900-01-01') < today loop
    if public.biometric_sync_member(r.id) = 'removed' then n := n + 1; end if;
  end loop;
  delete from public.biometric_commands where status in ('done', 'failed') and created_at < now() - interval '30 days';
  -- A command the machine took but never answered is asked again after an hour.
  update public.biometric_commands set status = 'pending', sent_at = null
  where status = 'sent' and sent_at < now() - interval '1 hour';
  delete from public.biometric_punches where punched_at < now() - interval '90 days';
  return n;
end $$;
revoke all on function public.run_biometric_jobs() from public, anon, authenticated;
select cron.schedule('edox-biometric', '5 * * * *', $cron$ select public.run_biometric_jobs() $cron$);

-- ==================================================================== The machine (called by the Edge Function)
create or replace function public.biometric_device_by_serial(p_sn text) returns public.biometric_devices
language sql stable security definer set search_path = '' as $$
  select * from public.biometric_devices
  where enabled and upper(serial_number) = upper(trim(coalesce(p_sn, ''))) limit 1 $$;
revoke all on function public.biometric_device_by_serial(text) from public, anon, authenticated;

-- First call after the machine starts: the upload starting points ("stamps"). Null = unknown machine.
create or replace function public.biometric_adms_hello(p_sn text, p_firmware text default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  d public.biometric_devices := public.biometric_device_by_serial(p_sn);
begin
  if d.id is null then return null; end if;
  update public.biometric_devices
  set last_seen_at = now(), status = 'online', firmware = coalesce(nullif(trim(p_firmware), ''), firmware)
  where id = d.id;
  return jsonb_build_object('att_stamp', d.att_stamp, 'op_stamp', d.op_stamp);
end $$;
revoke all on function public.biometric_adms_hello(text, text) from public, anon, authenticated;

-- Punches ([{pin, time: 'YYYY-MM-DD HH:MM:SS' India time}]) and records ([{kind, pin, slot, data}]).
-- Returns how many lines were taken.
create or replace function public.biometric_adms_upload(p_sn text, p_table text, p_stamp text, p_punches jsonb,
  p_records jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  d public.biometric_devices := public.biometric_device_by_serial(p_sn);
  p jsonb;
  r jsonb;
  v_at timestamptz;
  v_day date;
  v_member uuid;
  inserted bigint;
  open_row public.attendance;
  last_event timestamptz;
  n int := 0;
begin
  if d.id is null then return 0; end if;
  update public.biometric_devices set last_seen_at = now(), status = 'online',
    att_stamp = case when upper(p_table) = 'ATTLOG' then coalesce(nullif(p_stamp, ''), att_stamp) else att_stamp end,
    op_stamp = case when upper(p_table) <> 'ATTLOG' then coalesce(nullif(p_stamp, ''), op_stamp) else op_stamp end
  where id = d.id;

  for p in select * from jsonb_array_elements(coalesce(p_punches, '[]'::jsonb)) loop
    n := n + 1;
    begin
      v_at := ((p ->> 'time')::timestamp) at time zone 'Asia/Kolkata';
    exception when others then
      continue;
    end;
    -- Logs from before the machine was linked to EDOX are not attendance.
    if d.enabled_at is not null and v_at < d.enabled_at - interval '1 day' then continue; end if;
    select id into v_member from public.members
    where library_id = d.library_id and biometric_user_id = (p ->> 'pin') and deleted_at is null;
    insert into public.biometric_punches (device_id, library_id, pin, punched_at, member_id)
    values (d.id, d.library_id, p ->> 'pin', v_at, v_member)
    on conflict (device_id, pin, punched_at) do nothing
    returning id into inserted;
    if inserted is null or v_member is null or not d.record_attendance then continue; end if;
    inserted := null;

    -- Check in, or check out the open visit of that day. A second punch within 2 minutes is a repeat.
    v_day := (v_at at time zone 'Asia/Kolkata')::date;
    perform pg_advisory_xact_lock(hashtext('attendance:' || v_member::text));
    select greatest(max(a.check_in_at), max(a.check_out_at)) into last_event from public.attendance a
    where a.member_id = v_member and a.day = v_day;
    if last_event is not null and abs(extract(epoch from (v_at - last_event))) < 120 then continue; end if;
    select * into open_row from public.attendance a
    where a.member_id = v_member and a.day = v_day and a.check_out_at is null
    order by a.check_in_at desc limit 1;
    if open_row.id is not null and v_at > open_row.check_in_at then
      update public.attendance set check_out_at = v_at where id = open_row.id;
    else
      insert into public.attendance (library_id, member_id, day, check_in_at, source, device_id)
      values (d.library_id, v_member, v_day, v_at, 'biometric', 'machine:' || d.serial_number);
    end if;
    open_row := null;
  end loop;

  for r in select * from jsonb_array_elements(coalesce(p_records, '[]'::jsonb)) loop
    n := n + 1;
    if (r ->> 'kind') not in ('USERINFO', 'FINGERTMP', 'FACE', 'BIODATA') or coalesce(r ->> 'pin', '') = ''
       or length(coalesce(r ->> 'data', '')) not between 3 and 200000 then
      continue;
    end if;
    insert into public.biometric_templates (library_id, pin, kind, slot, data)
    values (d.library_id, r ->> 'pin', r ->> 'kind', coalesce(nullif(r ->> 'slot', ''), '0'), r ->> 'data')
    on conflict (library_id, pin, kind, slot) do update set data = excluded.data, updated_at = now();
    -- A user enrolled on the machine itself is on the machine.
    if (r ->> 'kind') = 'USERINFO' then
      update public.members set biometric_on_machine = true, biometric_synced_at = now()
      where library_id = d.library_id and biometric_user_id = (r ->> 'pin') and deleted_at is null
        and not biometric_on_machine;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.biometric_adms_upload(text, text, text, jsonb, jsonb) from public, anon, authenticated;

-- The machine asks for work: up to 20 commands, marked as sent.
create or replace function public.biometric_adms_commands(p_sn text) returns table (id bigint, command text)
language plpgsql security definer set search_path = '' as $$
declare
  d public.biometric_devices := public.biometric_device_by_serial(p_sn);
begin
  if d.id is null then return; end if;
  update public.biometric_devices set last_seen_at = now(), status = 'online' where biometric_devices.id = d.id;
  return query
  update public.biometric_commands c set status = 'sent', sent_at = now()
  where c.id in (select c2.id from public.biometric_commands c2
                 where c2.device_id = d.id and c2.status = 'pending' order by c2.id limit 20)
  returning c.id, c.command;
end $$;
revoke all on function public.biometric_adms_commands(text) from public, anon, authenticated;

-- Results [{id, return}]: 0 or more = done, below 0 = failed (the last failure is shown to the owner).
create or replace function public.biometric_adms_results(p_sn text, p_results jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  d public.biometric_devices := public.biometric_device_by_serial(p_sn);
  r jsonb;
  code int;
  n int := 0;
begin
  if d.id is null then return 0; end if;
  for r in select * from jsonb_array_elements(coalesce(p_results, '[]'::jsonb)) loop
    code := coalesce((r ->> 'return')::int, 0);
    update public.biometric_commands set status = case when code >= 0 then 'done' else 'failed' end,
      return_code = code, done_at = now()
    where device_id = d.id and id = (r ->> 'id')::bigint;
    if found then n := n + 1; end if;
    if code < 0 then
      update public.biometric_devices set last_error = format('The machine refused a change (code %s).', code)
      where id = d.id;
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.biometric_adms_results(text, jsonb) from public, anon, authenticated;

-- ==================================================================== The app
drop function if exists public.save_biometric_device(uuid, boolean, text, text, text, text, text, integer, text, text,
  text, text, text, text, text);
-- Owner: turn the machine on / off and its rules. Turning it on links the members that already have an ID.
create or replace function public.save_biometric_device(p_library uuid, p_enabled boolean, p_brand text default null,
  p_model text default null, p_serial_number text default null, p_location text default null,
  p_notes text default null, p_block_on_expiry boolean default true, p_grace_days int default 0,
  p_record_attendance boolean default true) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  clean_serial text := upper(nullif(trim(p_serial_number), ''));
  was_enabled boolean;
  m record;
begin
  if not public.is_library_owner(p_library) then
    raise exception 'Only the library owner can set up the biometric machine.' using errcode = '42501';
  end if;
  if not public.biometric_setup_allowed() then raise exception 'Biometric setup is turned off by Administration.'; end if;
  if p_enabled then
    if clean_serial is null then raise exception 'Enter the machine''s serial number.'; end if;
    if clean_serial !~ '^[A-Z0-9-]{4,40}$' then
      raise exception 'Enter the serial number as shown on the machine (letters and numbers).';
    end if;
    if p_brand is not null and p_brand not in ('eSSL', 'ZKTeco') then
      raise exception 'Only eSSL and ZKTeco machines are supported.';
    end if;
    if exists (select 1 from public.biometric_devices where enabled and upper(serial_number) = clean_serial
               and library_id <> p_library) then
      raise exception 'This machine is already linked to another library.';
    end if;
  end if;
  if coalesce(p_grace_days, 0) not between 0 and 30 then raise exception 'Grace days must be 0 to 30.'; end if;

  select enabled into was_enabled from public.biometric_devices where library_id = p_library;
  insert into public.biometric_devices as d (library_id, enabled, brand, model, serial_number, connection_type,
    location, notes, block_on_expiry, grace_days, record_attendance, enabled_at)
  values (p_library, coalesce(p_enabled, false), coalesce(p_brand, 'eSSL'), nullif(trim(p_model), ''), clean_serial,
    'cloud_adms', nullif(trim(p_location), ''), nullif(trim(p_notes), ''), coalesce(p_block_on_expiry, true),
    coalesce(p_grace_days, 0), coalesce(p_record_attendance, true), case when p_enabled then now() end)
  on conflict (library_id) do update set enabled = excluded.enabled, brand = excluded.brand, model = excluded.model,
    serial_number = excluded.serial_number, connection_type = 'cloud_adms', location = excluded.location,
    notes = excluded.notes, block_on_expiry = excluded.block_on_expiry, grace_days = excluded.grace_days,
    record_attendance = excluded.record_attendance,
    enabled_at = case when excluded.enabled and not d.enabled then now() else d.enabled_at end,
    -- Another machine: start its uploads from the beginning.
    att_stamp = case when upper(coalesce(d.serial_number, '')) <> coalesce(excluded.serial_number, '') then null
                     else d.att_stamp end,
    op_stamp = case when upper(coalesce(d.serial_number, '')) <> coalesce(excluded.serial_number, '') then null
                    else d.op_stamp end,
    last_error = null, updated_at = now();

  -- Rules changed or just turned on: bring every linked member in line.
  if p_enabled then
    for m in select id from public.members
             where library_id = p_library and biometric_user_id is not null and deleted_at is null loop
      perform public.biometric_sync_member(m.id);
    end loop;
  end if;
  return public.get_biometric_device(p_library);
end $$;
revoke all on function public.save_biometric_device(uuid, boolean, text, text, text, text, text, boolean, int, boolean)
  from public, anon;
grant execute on function public.save_biometric_device(uuid, boolean, text, text, text, text, text, boolean, int,
  boolean) to authenticated;

-- The machine as the owner sees it: settings, connection status, sync queue and what to set on the machine.
create or replace function public.get_biometric_device(p_library uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  d public.biometric_devices;
begin
  if not (public.is_library_owner(p_library) or public.is_platform_admin()) then
    raise exception 'Only the library owner can see the biometric machine.' using errcode = '42501';
  end if;
  select * into d from public.biometric_devices where library_id = p_library;
  if d.id is null then return null; end if;
  return to_jsonb(d) - 'att_stamp' - 'op_stamp' || jsonb_build_object(
    'status', public.biometric_device_status(d.last_seen_at),
    'pending_changes', (select count(*) from public.biometric_commands where device_id = d.id and status in ('pending', 'sent')),
    'failed_changes', (select count(*) from public.biometric_commands where device_id = d.id and status = 'failed'
                       and done_at > now() - interval '7 days'),
    'linked_members', (select count(*) from public.members where library_id = p_library
                       and biometric_user_id is not null and deleted_at is null),
    'members_on_machine', (select count(*) from public.members where library_id = p_library
                           and biometric_on_machine and deleted_at is null),
    'fingerprints_saved', (select count(distinct pin) from public.biometric_templates where library_id = p_library
                           and kind <> 'USERINFO'),
    'punches_today', (select count(*) from public.biometric_punches where device_id = d.id
                      and punched_at >= (date_trunc('day', now() at time zone 'Asia/Kolkata') at time zone 'Asia/Kolkata')),
    'unknown_ids', coalesce((select jsonb_agg(pin order by pin) from (
                      select distinct pin from public.biometric_punches where device_id = d.id and member_id is null
                      and punched_at > now() - interval '7 days' limit 20) u), '[]'::jsonb),
    'next_free_id', (select coalesce(max(n), 0) + 1 from (
                      select biometric_user_id::bigint n from public.members
                      where library_id = p_library and biometric_user_id is not null
                      union all select pin::bigint from public.biometric_templates
                      where library_id = p_library and pin ~ '^[0-9]{1,9}$') x),
    'server_address', (select value from public.app_settings where key = 'biometric_server_address'),
    'server_port', (select value from public.app_settings where key = 'biometric_server_port'));
end $$;

-- Staff with "Edit member details": the member's ID on the machine (the number the machine shows for that person).
-- Null unlinks. The old ID is left on the machine.
create or replace function public.set_member_biometric_id(p_member uuid, p_id text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  m public.members;
  clean text := nullif(trim(coalesce(p_id, '')), '');
  other text;
begin
  select * into m from public.members where id = p_member and deleted_at is null;
  if m.id is null then raise exception 'Member not found.'; end if;
  if not public.can_write_library(m.library_id, 'edit_members') then
    raise exception 'You do not have permission to edit members.' using errcode = '42501';
  end if;
  if clean is not null then
    if clean !~ '^[0-9]{1,9}$' then raise exception 'The machine ID is a number, like 12.'; end if;
    clean := (clean::bigint)::text; -- "007" and "7" are the same ID on the machine
    select full_name into other from public.members
    where library_id = m.library_id and biometric_user_id = clean and deleted_at is null and id <> m.id;
    if other is not null then
      raise exception 'BIOMETRIC_ID_TAKEN: ID % is already used by %.', clean, other;
    end if;
  end if;
  if clean is not distinct from m.biometric_user_id then return public.member_biometric(m.id); end if;
  update public.members set biometric_user_id = clean, biometric_on_machine = false where id = m.id;
  perform public.biometric_sync_member(m.id);
  return public.member_biometric(m.id);
end $$;

-- A member's machine link, for the member screen.
create or replace function public.member_biometric(p_member uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  m public.members;
begin
  select * into m from public.members where id = p_member;
  if m.id is null or not public.can_read_library(m.library_id) then raise exception 'Member not found.'; end if;
  return jsonb_build_object(
    'id', m.biometric_user_id,
    'on_machine', m.biometric_on_machine,
    'access_until', public.biometric_access_until(m.id),
    'fingerprints', (select count(*) from public.biometric_templates
                     where library_id = m.library_id and pin = m.biometric_user_id and kind <> 'USERINFO'),
    'pending', (select count(*) from public.biometric_commands where member_id = m.id and status in ('pending', 'sent')),
    'last_punch', (select max(punched_at) from public.biometric_punches where member_id = m.id));
end $$;

-- Owner: give every member without an ID the next free numbers (after the highest ID on the machine).
create or replace function public.assign_biometric_ids(p_library uuid) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  next_id bigint;
  m record;
  n int := 0;
begin
  if not public.can_write_library(p_library) then raise exception 'Only the library owner can do this.'; end if;
  if not exists (select 1 from public.biometric_devices where library_id = p_library and enabled) then
    raise exception 'Turn on the biometric machine first.';
  end if;
  perform pg_advisory_xact_lock(hashtext('biometric-ids:' || p_library::text));
  next_id := (public.get_biometric_device(p_library) ->> 'next_free_id')::bigint;
  for m in select id from public.members where library_id = p_library and biometric_user_id is null
           and deleted_at is null and personal_data_removed_at is null order by created_at loop
    update public.members set biometric_user_id = next_id::text, biometric_on_machine = false where id = m.id;
    perform public.biometric_sync_member(m.id);
    next_id := next_id + 1;
    n := n + 1;
  end loop;
  return n;
end $$;

-- Owner: send everything again (after resetting the machine, or when it was offline a long time).
create or replace function public.resync_biometric(p_library uuid) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  m record;
  n int := 0;
begin
  if not public.can_write_library(p_library) then raise exception 'Only the library owner can do this.'; end if;
  update public.members set biometric_on_machine = false
  where library_id = p_library and biometric_user_id is not null and deleted_at is null;
  for m in select id from public.members where library_id = p_library and biometric_user_id is not null
           and deleted_at is null loop
    if public.biometric_sync_member(m.id) = 'added' then n := n + 1; end if;
  end loop;
  return n;
end $$;

do $$ declare f text; begin
  foreach f in array array['public.set_member_biometric_id(uuid, text)', 'public.member_biometric(uuid)',
    'public.assign_biometric_ids(uuid)', 'public.resync_biometric(uuid)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Administration list: the real connection status.
do $$ declare d text := pg_get_functiondef('public.admin_biometric_devices'::regproc); begin
  d := replace(d, $q$coalesce(d.status, 'not_connected')$q$, $q$public.biometric_device_status(d.last_seen_at)$q$);
  if position('biometric_device_status' in d) = 0 then raise exception 'admin_biometric_devices patch did not apply'; end if;
  execute d;
end $$;

-- Administration settings: the relay address shown to owners ("set this on the machine").
do $$ declare d text := pg_get_functiondef('public.admin_save_settings'::regproc); begin
  d := replace(d, $q$    elsif not (k = any (texts)) then$q$,
    $q$    elsif k = 'biometric_server_address' then
      if v <> '' and v !~ '^[A-Za-z0-9.-]{3,100}$' then
        raise exception 'Enter the server address without http://, like adms.example.com.';
      end if;
    elsif k = 'biometric_server_port' then
      if v !~ '^[0-9]{1,5}$' or v::int not between 1 and 65535 then raise exception 'Enter a port from 1 to 65535.'; end if;
    elsif not (k = any (texts)) then$q$);
  if position('biometric_server_address' in d) = 0 then raise exception 'admin_save_settings patch did not apply'; end if;
  execute d;
end $$;

-- Backups leave out fingerprints, the command queue and raw punches (attendance itself is backed up).
do $$ declare d text := pg_get_functiondef('public.backup_table_list'::regproc); begin
  d := replace(d, $q$'device_tokens')$q$,
    $q$'device_tokens', 'biometric_templates', 'biometric_commands', 'biometric_punches')$q$);
  if position('biometric_templates' in d) = 0 then raise exception 'backup_table_list patch did not apply'; end if;
  execute d;
end $$;

-- ==================================================================== New members get the next free machine ID
-- (after the highest ID used by a member or seen on the machine), so they appear on the machine for enrolment.
create or replace function public.biometric_next_id(p_library uuid) returns bigint
language sql stable security definer set search_path = '' as $$
  select coalesce(max(n), 0) + 1 from (
    select biometric_user_id::bigint n from public.members
    where library_id = p_library and biometric_user_id is not null
    union all
    select pin::bigint from public.biometric_templates where library_id = p_library and pin ~ '^[0-9]{1,9}$') x $$;
revoke all on function public.biometric_next_id(uuid) from public, anon, authenticated;

create or replace function public.biometric_new_member_id() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.biometric_user_id is null
     and exists (select 1 from public.biometric_devices where library_id = new.library_id and enabled) then
    perform pg_advisory_xact_lock(hashtext('biometric-ids:' || new.library_id::text));
    new.biometric_user_id := public.biometric_next_id(new.library_id)::text;
  end if;
  return new;
end $$;
revoke all on function public.biometric_new_member_id() from public, anon, authenticated;
create trigger members_biometric_id before insert on public.members
  for each row execute function public.biometric_new_member_id();

-- The member screen also needs to know whether the library uses a machine (staff cannot read the machine setup).
create or replace function public.member_biometric(p_member uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  m public.members;
begin
  select * into m from public.members where id = p_member;
  if m.id is null or not public.can_read_library(m.library_id) then raise exception 'Member not found.'; end if;
  return jsonb_build_object(
    'machine_enabled', exists (select 1 from public.biometric_devices where library_id = m.library_id and enabled),
    'id', m.biometric_user_id,
    'on_machine', m.biometric_on_machine,
    'access_until', public.biometric_access_until(m.id),
    'fingerprints', (select count(*) from public.biometric_templates
                     where library_id = m.library_id and pin = m.biometric_user_id and kind <> 'USERINFO'),
    'pending', (select count(*) from public.biometric_commands where member_id = m.id and status in ('pending', 'sent')),
    'last_punch', (select max(punched_at) from public.biometric_punches where member_id = m.id));
end $$;
