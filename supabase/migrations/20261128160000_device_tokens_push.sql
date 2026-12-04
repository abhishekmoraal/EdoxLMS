-- Push notifications (Firebase Cloud Messaging, free tier only).
--
-- Before this there was no push at all: no device tokens, no sender, and the app never asked for notification
-- permission. Now each signed-in device that allowed notifications saves its FCM token here, and every row added to
-- public.notifications (daily summary, plan / trial messages, offers, Administration announcements ...) is also sent
-- as a push by the send_push Edge Function. The in-app notification list is unchanged.

-- ==================================================================== Device tokens
create table public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  library_id uuid references public.libraries (id) on delete set null,
  platform text not null check (platform in ('android', 'ios', 'web')),
  token text not null unique check (length(token) between 20 and 4096),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index device_tokens_user_idx on public.device_tokens (user_id);
alter table public.device_tokens enable row level security;

-- Users see and remove only their own tokens. Saving goes through register_device_token (a token can move to
-- another account on a shared device, which a plain insert could not do safely).
create policy device_tokens_select on public.device_tokens for select to authenticated
  using (user_id = (select auth.uid()));
create policy device_tokens_delete on public.device_tokens for delete to authenticated
  using (user_id = (select auth.uid()));
revoke all on public.device_tokens from anon;
revoke insert, update on public.device_tokens from authenticated;
grant select, delete on public.device_tokens to authenticated;

-- Save (or refresh) this device's token for the signed-in user. The library is the one open on the device, if any
-- (and only one the user belongs to).
create or replace function public.register_device_token(p_token text, p_platform text, p_library uuid default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  lib uuid := p_library;
begin
  if uid is null then raise exception 'Please sign in again.'; end if;
  if p_platform not in ('android', 'ios', 'web') then raise exception 'Unknown platform.'; end if;
  if coalesce(length(p_token), 0) not between 20 and 4096 then raise exception 'Invalid notification token.'; end if;
  if lib is not null and not public.can_read_library(lib) then lib := null; end if;
  insert into public.device_tokens (user_id, library_id, platform, token)
  values (uid, lib, p_platform, p_token)
  on conflict (token) do update
    set user_id = excluded.user_id, library_id = excluded.library_id, platform = excluded.platform, updated_at = now();
  -- At most 10 devices per account: drop the oldest.
  delete from public.device_tokens where id in (
    select id from public.device_tokens where user_id = uid order by updated_at desc offset 10);
end $$;
revoke all on function public.register_device_token(text, text, uuid) from public, anon;
grant execute on function public.register_device_token(text, text, uuid) to authenticated;

-- Logout: this device stops getting pushes for the account.
create or replace function public.unregister_device_token(p_token text) returns void
language sql security definer set search_path = '' as $$
  delete from public.device_tokens where token = p_token and user_id = auth.uid() $$;
revoke all on function public.unregister_device_token(text) from public, anon;
grant execute on function public.unregister_device_token(text) to authenticated;

-- ==================================================================== Send each new notification as a push
-- The Edge Function checks this token (kept in the private edox_secrets table) on every call.
insert into public.edox_secrets (key, value)
values ('push_hook_token', encode(extensions.gen_random_bytes(32), 'hex'))
on conflict (key) do nothing;

create extension if not exists pg_net;

create or replace function public.push_new_notification() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- Only users with a device that allowed notifications.
  if exists (select 1 from public.device_tokens where user_id = new.user_id) then
    begin
      perform net.http_post(
        url := 'https://nfawukwnuirgnpdldmuk.supabase.co/functions/v1/send_push',
        headers := jsonb_build_object('Content-Type', 'application/json',
          'x-push-token', (select value from public.edox_secrets where key = 'push_hook_token')),
        body := jsonb_build_object('notification_id', new.id),
        timeout_milliseconds := 10000);
    exception when others then
      -- A push is a bonus: the notification itself is always saved.
      raise warning 'push not queued: %', sqlerrm;
    end;
  end if;
  return new;
end $$;
revoke all on function public.push_new_notification() from public, anon, authenticated;

create trigger notifications_push after insert on public.notifications
  for each row execute function public.push_new_notification();

-- Backups leave device tokens out (they are per device and only useful to send pushes).
do $$ declare d text := pg_get_functiondef('public.backup_table_list'::regproc); begin
  d := replace(d, $q$'backup_settings')$q$, $q$'backup_settings', 'device_tokens')$q$);
  if position('device_tokens' in d) = 0 then raise exception 'backup_table_list patch did not apply'; end if;
  execute d;
end $$;
