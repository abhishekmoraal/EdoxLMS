-- member_announcements, final contract for the EDOX Member App:
-- * announcements created after p_since (required), oldest first, at most 500;
-- * suspended libraries are skipped;
-- * only announcement fields and the library name: never member data.
-- Replaces the first version (20261204120000), which also looked back at most 30 days and did not skip suspended
-- libraries. Closed to app users; only the Edge Function calls it (service role).

create or replace function public.announcements_since(p_since timestamptz, p_limit int default 500) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', a.id, 'library_id', a.library_id, 'library_name', a.library_name, 'message', a.message,
    'created_at', a.created_at) order by a.created_at, a.id), '[]'::jsonb)
  from (
    select an.id, an.library_id, l.name as library_name, an.message, an.created_at
    from public.announcements an
    join public.libraries l on l.id = an.library_id and l.suspended_at is null
    where p_since is not null and an.created_at > p_since
    order by an.created_at, an.id
    limit least(greatest(coalesce(p_limit, 500), 1), 500)
  ) a $$;
revoke all on function public.announcements_since(timestamptz, int) from public, anon, authenticated;
