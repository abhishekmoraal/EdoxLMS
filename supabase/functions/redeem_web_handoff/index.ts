// redeem_web_handoff: the website's /pay page sends the one-time token from the app. If it is unused and not
// expired it is marked used, and a new web session is created for the same user (no second OTP): the response holds
// a single-use magic-link hash that the website exchanges for its own session (supabase.auth.verifyOTP).
//
// Phone-only users get a private placeholder email (<user id>@handoff.edox.invalid) once, because Supabase creates
// magic links by email. It can never receive mail and is used only here.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

const sha256 = async (text: string) =>
  Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))))
    .map((b) => b.toString(16).padStart(2, '0')).join('');

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  let body: { token?: string };
  try {
    body = await req.json();
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }
  const token = (body.token ?? '').trim();
  if (token.length < 20 || token.length > 100) return json({ code: 'invalid', error: 'This link is not valid.' }, 400);

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: redeemed, error } = await admin.rpc('redeem_handoff_token', { p_hash: await sha256(token) });
  if (error || !redeemed) {
    return json({
      code: 'expired',
      error: 'This payment link has expired or was already used. Please tap Pay again in the app.',
    }, 401);
  }

  const userId = redeemed.user_id as string;
  const { data: found, error: userError } = await admin.auth.admin.getUserById(userId);
  if (userError || !found?.user) return json({ error: 'Account not found.' }, 404);
  let email = found.user.email;
  if (!email) {
    email = `${userId}@handoff.edox.invalid`;
    const { error: updateError } = await admin.auth.admin.updateUserById(userId, { email, email_confirm: true });
    if (updateError) {
      console.error('placeholder email', updateError.message);
      return json({ error: 'Could not sign you in on the website.' }, 500);
    }
  }
  const { data: link, error: linkError } = await admin.auth.admin.generateLink({ type: 'magiclink', email });
  if (linkError || !link?.properties?.hashed_token) {
    console.error('generateLink', linkError?.message);
    return json({ error: 'Could not sign you in on the website.' }, 500);
  }
  return json({
    token_hash: link.properties.hashed_token,
    user_id: userId,
    library_id: redeemed.library_id,
    intent: redeemed.intent,
  });
});
