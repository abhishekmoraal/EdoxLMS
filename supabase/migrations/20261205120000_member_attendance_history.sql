-- member_attendance_history: a member's past visits for the EDOX Member App (Edge Function of the same name, called
-- server to server with x-edox-api-key). Read-only; returns only that member's own visits.
--
-- LMS stores visits (check in / check out), not absences or leave, so every row has status "present".
-- Times are India time with the +05:30 offset. Newest first; page with p_before (the check_in_at of the last row).
-- Null when no member has this email (or not in p_library): the Edge Function answers 404 MEMBER_NOT_FOUND.

create or replace function public.member_attendance_history(p_email text, p_library uuid default null,
  p_from date default null, p_to date default null, p_limit int default 50, p_before timestamptz default null)
returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  today date := (now() at time zone 'Asia/Kolkata')::date;
  v_to date := coalesce(p_to, today);
  v_from date := coalesce(p_from, coalesce(p_to, today) - 30);
  v_limit int := least(greatest(coalesce(p_limit, 50), 1), 100);
  members uuid[];
  rows jsonb;
  n int;
begin
  select array_agg(m.id) into members from public.members m
  where m.email = lower(trim(coalesce(p_email, ''))) and m.deleted_at is null and m.personal_data_removed_at is null
    and (p_library is null or m.library_id = p_library);
  if members is null then return null; end if;

  select coalesce(jsonb_agg(v.row order by v.check_in_at desc), '[]'::jsonb), count(*) into rows, n
  from (
    select a.check_in_at, jsonb_build_object(
      'id', a.id,
      'library_id', a.library_id,
      'library_name', l.name,
      'date', a.day,
      'check_in_at', to_char(a.check_in_at at time zone 'Asia/Kolkata', 'YYYY-MM-DD"T"HH24:MI:SS') || '+05:30',
      'check_out_at', case when a.check_out_at is null then null
        else to_char(a.check_out_at at time zone 'Asia/Kolkata', 'YYYY-MM-DD"T"HH24:MI:SS') || '+05:30' end,
      'duration_minutes', case when a.check_out_at is null then null
        else floor(extract(epoch from (a.check_out_at - a.check_in_at)) / 60)::int end,
      'status', 'present') as row
    from public.attendance a
    join public.libraries l on l.id = a.library_id
    where a.member_id = any (members)
      and a.day between v_from and v_to
      and (p_before is null or a.check_in_at < p_before)
    order by a.check_in_at desc
    limit v_limit + 1
  ) v;

  -- One extra row tells whether there is more; it is not returned.
  if n > v_limit then
    rows := rows - v_limit;
  end if;
  return jsonb_build_object('attendance', rows, 'has_more', n > v_limit);
end $$;
revoke all on function public.member_attendance_history(text, uuid, date, date, int, timestamptz)
  from public, anon, authenticated;
