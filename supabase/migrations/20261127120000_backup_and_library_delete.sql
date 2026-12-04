-- Administration: permanent library delete, and backups (manual download + nightly to Google Drive).

-- ==================================================================== Permanent library delete
-- Rows stay undeletable, except inside admin_delete_library for the one library being deleted.
create or replace function public.refuse_delete() returns trigger
language plpgsql set search_path = '' as $$
declare
  deleting text := coalesce(current_setting('edox.deleting_library', true), '');
  row_library text := case when tg_table_name = 'libraries' then to_jsonb(old) ->> 'id'
                           else to_jsonb(old) ->> 'library_id' end;
begin
  if deleting <> '' and deleting = row_library then
    return old;
  end if;
  raise exception '% are never deleted. Update them instead (an unpaid member or library simply expires).',
    case tg_table_name
      when 'libraries' then 'Libraries'
      when 'members' then 'Members'
      when 'member_shifts' then 'Member shifts'
      when 'invoices' then 'Invoices'
      else 'Payments' end;
end $$;

-- Deletes a library and everything in it (members, seats, payments, attendance, lockers, staff ...).
-- [p_confirm_name] must be the library's name. The activity log keeps a record (without the library link).
create or replace function public.admin_delete_library(p_library uuid, p_confirm_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  lib public.libraries;
  owner_email text;
  counts jsonb;
begin
  perform public.require_admin_permission('libraries');
  select * into lib from public.libraries where id = p_library for update;
  if lib.id is null then raise exception 'Library not found.'; end if;
  if trim(coalesce(p_confirm_name, '')) <> lib.name then
    raise exception 'Type the library name exactly to confirm.';
  end if;
  select email into owner_email from public.profiles where id = lib.owner_id;
  counts := jsonb_build_object(
    'members', (select count(*) from public.members where library_id = lib.id),
    'seats', (select count(*) from public.seats where library_id = lib.id),
    'payments', (select count(*) from public.payments where library_id = lib.id),
    'attendance', (select count(*) from public.attendance where library_id = lib.id));

  perform set_config('edox.deleting_library', lib.id::text, true);
  delete from public.attendance where library_id = lib.id;
  delete from public.member_attendance_devices where library_id = lib.id;
  delete from public.attendance_qr where library_id = lib.id;
  delete from public.invoices where library_id = lib.id;
  delete from public.payments where library_id = lib.id;
  delete from public.member_events where library_id = lib.id;
  delete from public.member_shifts where library_id = lib.id;
  delete from public.members where library_id = lib.id;
  delete from public.seats where library_id = lib.id;
  delete from public.lockers where library_id = lib.id;
  delete from public.shifts where library_id = lib.id;
  delete from public.library_staff where library_id = lib.id;
  delete from public.expenses where library_id = lib.id;
  delete from public.expense_categories where library_id = lib.id;
  delete from public.salary_staff where library_id = lib.id;
  delete from public.announcements where library_id = lib.id;
  delete from public.notifications where library_id = lib.id;
  delete from public.support_messages where library_id = lib.id;
  delete from public.biometric_device_secrets where device_id in
    (select id from public.biometric_devices where library_id = lib.id);
  delete from public.biometric_devices where library_id = lib.id;
  delete from public.scheduled_plan_changes where library_id = lib.id;
  delete from public.subscription_orders where library_id = lib.id;
  delete from public.subscription_history where library_id = lib.id;
  delete from public.library_subscriptions where library_id = lib.id;
  delete from public.web_handoff_tokens where library_id = lib.id;
  update public.admin_activity_log set library_id = null,
    details = details || jsonb_build_object('library_name', lib.name)
  where library_id = lib.id;
  delete from public.libraries where id = lib.id;
  perform set_config('edox.deleting_library', '', true);

  perform public.log_admin_action('library_deleted', null,
    jsonb_build_object('library_name', lib.name, 'owner_email', owner_email) || counts);
  return jsonb_build_object('deleted', true, 'name', lib.name) || counts;
end $$;
grant execute on function public.admin_delete_library(uuid, text) to authenticated;

-- ==================================================================== Backups
create table public.backups (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('manual', 'nightly')),
  status text not null default 'running' check (status in ('running', 'done', 'failed', 'skipped')),
  size_bytes bigint,
  tables integer,
  rows bigint,
  files integer,
  drive_file_id text,
  error text,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  finished_at timestamptz
);
create index backups_created_idx on public.backups (created_at desc);
alter table public.backups enable row level security;
revoke all on public.backups from anon, authenticated;
grant select on public.backups to authenticated;
create policy backups_select on public.backups for select to authenticated using (public.is_platform_admin());

-- One row: the Google Drive connection and the token the nightly job sends (made here, never shown).
create table public.backup_settings (
  id boolean primary key default true check (id),
  drive_email text,
  drive_folder_id text,
  drive_connected_at timestamptz,
  oauth_state text,
  oauth_state_expires_at timestamptz,
  cron_token text not null default encode(extensions.gen_random_bytes(32), 'hex')
);
insert into public.backup_settings default values;
alter table public.backup_settings enable row level security;
revoke all on public.backup_settings from anon, authenticated;

-- Administration's view of the backup setup (no secrets).
create or replace function public.admin_backup_status() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public.require_platform_admin();
  return (select jsonb_build_object('drive_connected', s.drive_connected_at is not null, 'drive_email', s.drive_email,
    'drive_connected_at', s.drive_connected_at) from public.backup_settings s);
end $$;
grant execute on function public.admin_backup_status() to authenticated;

create or replace function public.admin_disconnect_drive() returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_admin_permission('settings');
  update public.backup_settings set drive_email = null, drive_folder_id = null, drive_connected_at = null;
  delete from public.edox_secrets where key = 'google_drive_refresh_token';
  perform public.log_admin_action('drive_disconnected', null);
end $$;
grant execute on function public.admin_disconnect_drive() to authenticated;

-- Tables a backup contains (everything in public except secrets and short-lived security records).
create or replace function public.backup_table_list() returns text[]
language sql stable security definer set search_path = '' as $$
  select array_agg(table_name::text order by table_name::text) from information_schema.tables
  where table_schema = 'public' and table_type = 'BASE TABLE'
    and table_name not in ('edox_secrets', 'biometric_device_secrets', 'attendance_nonces', 'otp_send_log',
                           'otp_attempts', 'web_handoff_tokens', 'backup_settings') $$;
revoke execute on function public.backup_table_list() from public, anon, authenticated;

-- Nightly job: asks the admin_backup Edge Function to upload a backup to Google Drive (3:00 AM IST).
create extension if not exists pg_net;
select cron.schedule('edox-nightly-backup', '30 21 * * *', $cron$
  select net.http_post(
    url := 'https://nfawukwnuirgnpdldmuk.supabase.co/functions/v1/admin_backup',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-backup-token', (select cron_token from public.backup_settings)),
    body := '{"mode": "nightly"}'::jsonb,
    timeout_milliseconds := 10000)
$cron$);
