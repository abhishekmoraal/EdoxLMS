-- WhatsApp OTP: at most 1 OTP per number per 60 seconds and 5 per hour. The send-whatsapp-otp Edge Function (Supabase
-- "Send SMS" hook) claims a slot before calling MSG91 and gives it back if MSG91 fails. Supabase itself creates and
-- checks the OTP; nothing here stores it.

create table public.otp_send_log (
  id bigint generated always as identity primary key,
  phone text not null,
  sent_at timestamptz not null default now()
);
create index otp_send_log_phone_idx on public.otp_send_log (phone, sent_at desc);

-- Only the Edge Function (service role) uses it.
alter table public.otp_send_log enable row level security;
revoke all on public.otp_send_log from anon, authenticated;

-- Returns {"ok": true, "id": ...} or {"ok": false, "message": ...}.
create or replace function public.claim_otp_send(p_phone text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  new_id bigint;
begin
  perform pg_advisory_xact_lock(hashtext('otp:' || p_phone));
  delete from public.otp_send_log where phone = p_phone and sent_at < now() - interval '1 day';
  if exists (select 1 from public.otp_send_log where phone = p_phone and sent_at > now() - interval '60 seconds') then
    return jsonb_build_object('ok', false, 'message', 'Please wait a minute before asking for a new OTP.');
  end if;
  if (select count(*) from public.otp_send_log where phone = p_phone and sent_at > now() - interval '1 hour') >= 5 then
    return jsonb_build_object('ok', false, 'message', 'Too many OTP requests. Please try again after an hour.');
  end if;
  insert into public.otp_send_log (phone) values (p_phone) returning id into new_id;
  return jsonb_build_object('ok', true, 'id', new_id);
end $$;

-- MSG91 did not send it: the slot does not count.
create or replace function public.release_otp_send(p_id bigint) returns void
language sql security definer set search_path = '' as $$
  delete from public.otp_send_log where id = p_id $$;

revoke execute on function public.claim_otp_send(text) from anon, public, authenticated;
revoke execute on function public.release_otp_send(bigint) from anon, public, authenticated;
grant execute on function public.claim_otp_send(text) to service_role;
grant execute on function public.release_otp_send(bigint) to service_role;
