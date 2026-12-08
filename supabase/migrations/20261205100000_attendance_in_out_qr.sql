-- Two attendance QRs per library: one at the entrance (IN) and one at the exit (OUT), instead of one QR that
-- toggles. The library's existing QR becomes its IN QR (a printed copy keeps working for check-in); each library
-- gets a new OUT QR. Both codes look the same ("EDOXATT1.<token>.<signature>"): the server knows which is which,
-- so the EDOX member app sends exactly the same request as before.
--
-- IN:  checks in. Already checked in (an open visit) -> "ALREADY_IN". After checking out, IN starts a new visit.
-- OUT: checks out the open visit (also one that started yesterday, for night shifts). None -> "NOT_CHECKED_IN".

-- ==================================================================== Codes
alter table public.attendance_qr add column out_token_id text unique;
update public.attendance_qr set out_token_id = encode(extensions.gen_random_bytes(16), 'hex') where out_token_id is null;
alter table public.attendance_qr alter column out_token_id set not null;
comment on column public.attendance_qr.token_id is 'The IN QR (check-in).';
comment on column public.attendance_qr.out_token_id is 'The OUT QR (check-out).';

-- Which QR a scanned code is: {library_id, kind: in | out}, or null when invented, changed or replaced.
create or replace function public.attendance_qr_for_code(p_code text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  parts text[] := string_to_array(coalesce(p_code, ''), '.');
  q public.attendance_qr;
begin
  if array_length(parts, 1) <> 3 or parts[1] <> 'EDOXATT1' then return null; end if;
  if public.attendance_qr_code(parts[2]) <> p_code then return null; end if;
  select * into q from public.attendance_qr where token_id = parts[2] or out_token_id = parts[2];
  if q.library_id is null then return null; end if;
  return jsonb_build_object('library_id', q.library_id, 'kind', case when q.out_token_id = parts[2] then 'out' else 'in' end);
end $$;
revoke execute on function public.attendance_qr_for_code(text) from public, anon, authenticated;

-- The library of a scanned code (IN or OUT), or null. Used by the distance check (attendance_location_for_code).
create or replace function public.attendance_library_for_code(p_code text) returns uuid
language sql stable security definer set search_path = '' as $$
  select (public.attendance_qr_for_code(p_code) ->> 'library_id')::uuid $$;
revoke execute on function public.attendance_library_for_code(text) from public, anon, authenticated;

-- Owner: both QRs (made on first use). "code" stays the IN QR for older app versions.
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
    insert into public.attendance_qr (library_id, token_id, out_token_id, created_by)
    values (p_library, encode(extensions.gen_random_bytes(16), 'hex'), encode(extensions.gen_random_bytes(16), 'hex'),
      auth.uid()) returning * into q;
  end if;
  return jsonb_build_object(
    'code', public.attendance_qr_code(q.token_id),
    'in_code', public.attendance_qr_code(q.token_id),
    'out_code', public.attendance_qr_code(q.out_token_id),
    'version', q.version, 'created_at', q.created_at);
end $$;
revoke all on function public.get_attendance_qr(uuid) from public, anon;
grant execute on function public.get_attendance_qr(uuid) to authenticated;

-- Owner: new IN and OUT QRs; the old ones stop working at once.
create or replace function public.regenerate_attendance_qr(p_library uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_library_owner(p_library) then
    raise exception 'Only the library owner can regenerate the attendance QR.' using errcode = '42501';
  end if;
  insert into public.attendance_qr (library_id, token_id, out_token_id, created_by)
  values (p_library, encode(extensions.gen_random_bytes(16), 'hex'), encode(extensions.gen_random_bytes(16), 'hex'),
    auth.uid())
  on conflict (library_id) do update set token_id = excluded.token_id, out_token_id = excluded.out_token_id,
    version = public.attendance_qr.version + 1, created_at = now(), created_by = auth.uid();
  insert into public.notifications (user_id, library_id, kind, title, body)
  values (auth.uid(), p_library, 'system', 'Attendance QRs regenerated',
    'New IN and OUT QRs are active. The old ones no longer work: replace both printed QRs.');
  return public.get_attendance_qr(p_library);
end $$;
revoke all on function public.regenerate_attendance_qr(uuid) from public, anon;
grant execute on function public.regenerate_attendance_qr(uuid) to authenticated;

-- ==================================================================== Scans
-- Same checks as before (request id, valid QR, active library, distance, member, plan, registered phone, repeat
-- scans); then IN checks in and OUT checks out instead of toggling.
create or replace function public.record_qr_attendance(p_code text, p_email text, p_device_id text,
  p_device_info jsonb, p_lat double precision, p_lng double precision, p_accuracy double precision,
  p_distance double precision, p_nonce text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  lib public.libraries;
  m public.members;
  bound public.member_attendance_devices;
  qr jsonb;
  open_row public.attendance;
  today date := (now() at time zone 'Asia/Kolkata')::date;
  result jsonb;
begin
  if p_nonce is null or length(p_nonce) < 16 then raise exception 'BAD_REQUEST: Missing request id.'; end if;
  insert into public.attendance_nonces (nonce) values (p_nonce) on conflict do nothing;
  if not found then raise exception 'REPLAY: This request was already used.'; end if;

  qr := public.attendance_qr_for_code(p_code);
  select * into lib from public.libraries where id = (qr ->> 'library_id')::uuid;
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

  -- The open visit: started today, or yesterday and still open (night shifts end after midnight).
  perform pg_advisory_xact_lock(hashtext('attendance:' || m.id::text));
  select * into open_row from public.attendance a
  where a.member_id = m.id and a.check_out_at is null and a.day >= today - 1
    and a.check_in_at > now() - interval '20 hours'
  order by a.check_in_at desc limit 1;

  if qr ->> 'kind' = 'out' then
    if open_row.id is null then
      raise exception 'NOT_CHECKED_IN: You have not checked in yet. Scan the IN QR when you arrive.';
    end if;
    update public.attendance set check_out_at = now() where id = open_row.id;
    result := jsonb_build_object('action', 'check_out', 'at', now(), 'check_in_at', open_row.check_in_at);
  else
    if open_row.id is not null then
      raise exception 'ALREADY_IN: You are already checked in. Scan the OUT QR when you leave.';
    end if;
    insert into public.attendance (library_id, member_id, day, source, device_id, latitude, longitude, accuracy_m,
      distance_m)
    values (lib.id, m.id, today, 'qr', p_device_id, p_lat, p_lng, p_accuracy, p_distance);
    result := jsonb_build_object('action', 'check_in', 'at', now());
  end if;
  return result || jsonb_build_object('qr', qr ->> 'kind', 'member_name', m.full_name, 'library_name', lib.name);
end $$;
revoke execute on function public.record_qr_attendance(text, text, text, jsonb, double precision, double precision,
  double precision, double precision, text) from public, anon, authenticated;
