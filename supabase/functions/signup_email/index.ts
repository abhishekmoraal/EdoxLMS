// signup_email: "Create your ID" with email + password while Administration has turned OFF
// "Require email verification on sign up". The account is created already confirmed (no email is sent), then the
// app signs in with the password. Supabase "Confirm email" stays ON for the project, so normal sign-ups (setting ON)
// still need the verification link.
//
// Body: { email, password, mobile }
// Answers: 200 { ok: true } | 409 { code: 'VERIFY_ON' } (the setting is on: the app uses the normal sign-up)
//          409 { code: 'ALREADY_REGISTERED' } | 400 { code, error } | 429 { code: 'TOO_MANY' }
// Runs with the service role on the server only; the key never reaches the app.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });
const refuse = (code: string, error: string, status = 400) => json({ ok: false, code, error }, status);

const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { autoRefreshToken: false, persistSession: false },
});

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  // The setting decides, on the server.
  const { data: setting } = await admin.from('app_settings').select('value')
    .eq('key', 'auth_require_email_verification').maybeSingle();
  if ((setting?.value ?? 'true') !== 'false') {
    return refuse('VERIFY_ON', 'Email verification is on. Use the normal sign-up.', 409);
  }

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch (_) {
    return refuse('BAD_REQUEST', 'Invalid request.');
  }
  const email = String(body.email ?? '').trim().toLowerCase();
  const password = String(body.password ?? '');
  const mobile = String(body.mobile ?? '').replace(/\D/g, '').replace(/^91(?=\d{10}$)/, '');

  // The same rules as the app (and Supabase's password settings).
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return refuse('BAD_EMAIL', 'Enter a valid email.');
  if (password.length < 8 || !/[A-Z]/.test(password) || !/[a-z]/.test(password) || !/[0-9]/.test(password)) {
    return refuse('WEAK_PASSWORD', 'Use 8+ characters with upper and lower case letters and a number.');
  }
  if (!/^[6-9][0-9]{9}$/.test(mobile)) return refuse('BAD_MOBILE', 'Enter a valid 10-digit mobile number.');

  // At most 5 sign-ups an hour from one network address (stored only as a hash).
  const ip = (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim() || 'unknown';
  const { data: allowed } = await admin.rpc('claim_signup_slot', { p_ip_hash: await sha256(`edox-signup:${ip}`) });
  if (allowed !== true) return refuse('TOO_MANY', 'Too many sign-ups. Please wait a while and try again.', 429);

  const { error } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { mobile },
  });
  if (error) {
    const code = (error as { code?: string }).code ?? '';
    if (code === 'email_exists' || code === 'user_already_exists' || /already/i.test(error.message)) {
      return refuse('ALREADY_REGISTERED', 'This email is already registered.', 409);
    }
    if (code === 'weak_password') return refuse('WEAK_PASSWORD', error.message);
    console.error('createUser', code, error.message);
    return refuse('ERROR', 'Could not create your ID. Please try again.', 500);
  }
  return json({ ok: true });
});
