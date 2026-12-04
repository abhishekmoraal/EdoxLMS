-- Library announcements for the EDOX member app (Edge Function member_announcements).
--
-- The member app's server polls this every few minutes with the time it last saw ("since") and pushes each new
-- announcement to that library's members. Server to server only: the Edge Function checks EDOX_APP_API_KEY and is
-- the only caller (this function is closed to app users).

create index if not exists announcements_created_idx on public.announcements (created_at, id);

-- Announcements after [p_since] (at most 30 days back), oldest first, at most [p_limit] (1–500).
create or replace function public.announcements_since(p_since timestamptz, p_limit int default 500) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', a.id, 'library_id', a.library_id, 'library_name', l.name, 'message', a.message, 'created_at', a.created_at)
    order by a.created_at, a.id), '[]'::jsonb)
  from (
    select * from public.announcements
    where created_at > greatest(coalesce(p_since, now() - interval '30 days'), now() - interval '30 days')
    order by created_at, id
    limit least(greatest(coalesce(p_limit, 500), 1), 500)
  ) a
  join public.libraries l on l.id = a.library_id $$;
revoke all on function public.announcements_since(timestamptz, int) from public, anon, authenticated;
