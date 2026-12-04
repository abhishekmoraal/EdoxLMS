-- Biometric machine setup (placeholder): the owner saves the machine's details; nothing connects to it yet.
-- TODO(biometric): push a member's validity to the machine on payment, block access on expiry, pull attendance logs.
--
-- Secrets (API key, API secret, comm key) are stored in Supabase Vault; the table keeps only the Vault ids in a
-- private table nobody can read through the API. The app only learns whether each secret is saved.
-- Access: the library owner reads/writes their own library's row; platform admins read all; staff have no access.
-- Administration can turn the whole feature off (app_settings "biometric_setup_allowed").

create table public.biometric_devices (
  id uuid primary key default gen_random_uuid(),
  library_id uuid not null unique references public.libraries (id),
  enabled boolean not null default false,
  brand text check (brand in ('eSSL', 'ZKTeco', 'Realtime', 'Mantra', 'Other')),
  model text,
  serial_number text,
  connection_type text check (connection_type in ('cloud_adms', 'lan')),
  ip_address text,
  port int check (port between 1 and 65535),
  server_url text,
  device_id text,
  location text,
  notes text,
  status text not null default 'not_connected',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Vault ids of the secrets. RLS on with no policies and no grants: only the functions below use it.
create table public.biometric_device_secrets (
  device_id uuid primary key references public.biometric_devices (id),
  api_key uuid,
  api_secret uuid,
  comm_key uuid
);

-- For later: the member's user id on the machine. Not shown in the app yet.
alter table public.members add column biometric_user_id text;

insert into public.app_settings (key, value) values ('biometric_setup_allowed', 'true') on conflict (key) do nothing;

-- -------------------------------------------------------------------- Access
alter table public.biometric_devices enable row level security;
alter table public.biometric_device_secrets enable row level security;
create policy biometric_devices_select on public.biometric_devices for select to authenticated
  using (public.is_library_owner(library_id) or public.is_platform_admin());
revoke all on public.biometric_devices from anon;
revoke insert, update, delete on public.biometric_devices from authenticated;
revoke all on public.biometric_device_secrets from anon, authenticated;

-- -------------------------------------------------------------------- Functions
-- Administration's switch: when off, the Biometric option is hidden for every library and saving is refused.
create or replace function public.biometric_setup_allowed() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select value from public.app_settings where key = 'biometric_setup_allowed'), 'true') = 'true' $$;

-- Saves a secret in Vault (new, or replacing the old one). Returns its Vault id.
create or replace function public.biometric_store_secret(p_id uuid, p_value text, p_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
begin
  if p_id is null then
    return vault.create_secret(p_value, p_name, 'EDOX biometric device secret');
  end if;
  perform vault.update_secret(p_id, p_value);
  return p_id;
end $$;

-- The device of a library as the app sees it: every field except the secrets, which are only "saved" or not.
create or replace function public.get_biometric_device(p_library uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  d public.biometric_devices;
  s public.biometric_device_secrets;
begin
  if not (public.is_library_owner(p_library) or public.is_platform_admin()) then
    raise exception 'Only the library owner can see the biometric machine.' using errcode = '42501';
  end if;
  select * into d from public.biometric_devices where library_id = p_library;
  if d.id is null then return null; end if;
  select * into s from public.biometric_device_secrets where device_id = d.id;
  return to_jsonb(d) || jsonb_build_object(
    'has_api_key', s.api_key is not null,
    'has_api_secret', s.api_secret is not null,
    'has_comm_key', s.comm_key is not null);
end $$;

-- Owner saves the machine's details. A secret left empty keeps the saved one.
create or replace function public.save_biometric_device(
  p_library uuid, p_enabled boolean, p_brand text default null, p_model text default null,
  p_serial_number text default null, p_connection_type text default null, p_ip_address text default null,
  p_port int default null, p_server_url text default null, p_device_id text default null,
  p_location text default null, p_notes text default null,
  p_api_key text default null, p_api_secret text default null, p_comm_key text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  dev_id uuid;
  s public.biometric_device_secrets;
  clean_serial text := nullif(trim(p_serial_number), '');
  clean_ip text := nullif(trim(p_ip_address), '');
begin
  if not public.is_library_owner(p_library) then
    raise exception 'Only the library owner can set up the biometric machine.' using errcode = '42501';
  end if;
  if not public.biometric_setup_allowed() then
    raise exception 'Biometric setup is turned off by Administration.';
  end if;
  if p_enabled then
    if clean_serial is null then raise exception 'Enter the device serial number.'; end if;
    if p_connection_type = 'lan' and clean_ip is not null and clean_ip !~
       '^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$' then
      raise exception 'Enter a valid IP address, like 192.168.1.201.';
    end if;
  end if;

  insert into public.biometric_devices as d (library_id, enabled, brand, model, serial_number, connection_type,
    ip_address, port, server_url, device_id, location, notes)
  values (p_library, coalesce(p_enabled, false), p_brand, nullif(trim(p_model), ''), clean_serial, p_connection_type,
    clean_ip, p_port, nullif(trim(p_server_url), ''), nullif(trim(p_device_id), ''), nullif(trim(p_location), ''),
    nullif(trim(p_notes), ''))
  on conflict (library_id) do update set enabled = excluded.enabled, brand = excluded.brand, model = excluded.model,
    serial_number = excluded.serial_number, connection_type = excluded.connection_type,
    ip_address = excluded.ip_address, port = excluded.port, server_url = excluded.server_url,
    device_id = excluded.device_id, location = excluded.location, notes = excluded.notes, updated_at = now()
  returning d.id into dev_id;

  insert into public.biometric_device_secrets (device_id) values (dev_id) on conflict (device_id) do nothing;
  select * into s from public.biometric_device_secrets where device_id = dev_id for update;
  if nullif(p_api_key, '') is not null then
    s.api_key := public.biometric_store_secret(s.api_key, p_api_key, null);
  end if;
  if nullif(p_api_secret, '') is not null then
    s.api_secret := public.biometric_store_secret(s.api_secret, p_api_secret, null);
  end if;
  if nullif(p_comm_key, '') is not null then
    s.comm_key := public.biometric_store_secret(s.comm_key, p_comm_key, null);
  end if;
  update public.biometric_device_secrets set api_key = s.api_key, api_secret = s.api_secret, comm_key = s.comm_key
  where device_id = dev_id;

  -- TODO(biometric): test the connection and push members to the machine here (not built yet).
  return public.get_biometric_device(p_library);
end $$;

-- Administration: every library with its machine (if any). No secrets.
create or replace function public.admin_biometric_devices()
returns table (library_id uuid, library_name text, enabled boolean, brand text, connection_type text,
  serial_number text, status text, updated_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.is_platform_admin() then
    raise exception 'Only Administration can see this.' using errcode = '42501';
  end if;
  return query
    select l.id, l.name, coalesce(d.enabled, false), d.brand, d.connection_type, d.serial_number,
           coalesce(d.status, 'not_connected'), d.updated_at
    from public.libraries l left join public.biometric_devices d on d.library_id = l.id
    order by l.name;
end $$;

revoke execute on function public.biometric_store_secret(uuid, text, text) from anon, public, authenticated;
revoke execute on function public.biometric_setup_allowed() from anon, public;
revoke execute on function public.get_biometric_device(uuid) from anon, public;
revoke execute on function public.save_biometric_device(uuid, boolean, text, text, text, text, text, int, text, text,
  text, text, text, text, text) from anon, public;
revoke execute on function public.admin_biometric_devices() from anon, public;
grant execute on function public.biometric_setup_allowed() to authenticated;
grant execute on function public.get_biometric_device(uuid) to authenticated;
grant execute on function public.save_biometric_device(uuid, boolean, text, text, text, text, text, int, text, text,
  text, text, text, text, text) to authenticated;
grant execute on function public.admin_biometric_devices() to authenticated;
