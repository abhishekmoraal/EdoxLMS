// verify_otp: checks a login OTP and counts wrong codes. After the number of wrong attempts set by Administration
// the number is blocked for a while (the WhatsApp send hook also refuses new codes while it is blocked).
// On success it returns the normal Supabase session, which the app stores (no extra login step).
//
// Note: Supabase limits code checks per IP address (Auth > Rate limits > Verification requests). All logins pass
// through this function, so raise that limit if many people sign in at the same time.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

const timeInIndia = (iso: string) =>
  new Date(iso).toLocaleTimeString('en-IN', { timeZone: 'Asia/Kolkata', hour: '2-digit', minute: '2-digit' });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  let body: { phone?: string; token?: string };
  try {
    body = await req.json();
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }
  const phone = (body.phone ?? '').replace(/\D/g, '');
  const token = (body.token ?? '').replace(/\D/g, '');
  if (!/^91[6-9][0-9]{9}$/.test(phone) || token.length !== 6) {
    return json({ code: 'otp_invalid', error: 'Enter the 6-digit OTP.' }, 400);
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? Deno.env.get('SUPABASE_PUBLISHABLE_KEY')!;
  const admin = createClient(supabaseUrl, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

  const { data: blocked } = await admin.rpc('otp_blocked_until', { p_phone: phone });
  if (blocked) {
    return json({ code: 'otp_blocked', error: `Too many wrong OTPs. Try again after ${timeInIndia(blocked)}.` }, 429);
  }

  const response = await fetch(`${supabaseUrl}/auth/v1/verify`, {
    method: 'POST',
    headers: { apikey: anonKey, 'Content-Type': 'application/json' },
    body: JSON.stringify({ type: 'sms', phone, token }),
  });
  const result = await response.json();
  if (response.ok && result?.access_token) {
    await admin.rpc('otp_record_success', { p_phone: phone });
    return json({ session: result });
  }

  if (response.status === 429) {
    return json({ code: 'rate_limited', error: 'Too many attempts. Please wait a minute and try again.' }, 429);
  }
  const { data: attempt } = await admin.rpc('otp_record_failure', { p_phone: phone });
  if (attempt?.blocked_until) {
    return json({
      code: 'otp_blocked',
      error: `Too many wrong OTPs. Try again after ${timeInIndia(attempt.blocked_until)}.`,
    }, 429);
  }
  const left = Number(attempt?.left ?? 0);
  return json({
    code: 'otp_invalid',
    error: `Wrong or expired OTP. ${left} attempt${left === 1 ? '' : 's'} left.`,
    attempts_left: left,
  }, 400);
});
