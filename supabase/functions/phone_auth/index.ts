// phone_auth: phone number login for EDOX Library. Accounts are Supabase email + password accounts whose email is
// made up from the number (91XXXXXXXXXX@phone.edoxlms.app); they are created already confirmed, so no email is ever
// sent. Without OTP the app signs in directly with that email and the password; this function is needed for sign up,
// for sign in while "Require OTP on sign in" is on, for "Forgot password" (OTP) and for moving an old email account
// to phone login. Deployed with verify_jwt off; "migrate" checks the user's own token.
//
// Body: { action, ... }
//   config                                         -> { otp_signup, otp_signin, otp_ready }
//   send_otp       { mobile, purpose }             purpose: signup | signin | reset | migrate -> { ok, resend_after }
//   sign_up        { name, mobile, password, otp? }  -> { session }   (otp while "Require OTP on sign up" is on)
//   sign_in        { mobile, password, otp }         -> { session }   (only while "Require OTP on sign in" is on)
//   reset_password { mobile, otp, password }         -> { session }   (only while an OTP setting is on)
//   migrate        { mobile, password, otp? }        -> { ok, mobile } (Authorization: Bearer <the user's token>)
// Errors: { code, error } (400 / 401 / 404 / 409 / 429 / 500 / 502 / 503).
//
// OTP: 6 digits, 5 minutes, a new one after 30 seconds, at most 5 an hour, 5 attempts (public.phone_otp_*). Only an
// HMAC of the code is stored. Sent with MSG91 (secrets in Supabase > Edge Functions > Secrets, never in the app):
//   MSG91_AUTHKEY                      MSG91 auth key
//   WhatsApp: MSG91_INTEGRATED_NUMBER, MSG91_TEMPLATE_NAME (OTP = body variable 1), optional MSG91_TEMPLATE_NAMESPACE,
//             MSG91_LANGUAGE (default en), MSG91_TEMPLATE_HAS_BUTTON ("true": copy-code button gets the OTP too)
//   SMS (used when WhatsApp is not set up): MSG91_SMS_TEMPLATE_ID (an approved OTP template)
import { createClient, type Session } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });
const refuse = (code: string, error: string, status = 400, extra: Record<string, unknown> = {}) =>
  json({ code, error, ...extra }, status);

const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? Deno.env.get('SUPABASE_PUBLISHABLE_KEY')!;
const noSession = { auth: { autoRefreshToken: false, persistSession: false } };
const admin = createClient(supabaseUrl, serviceKey, noSession);

const env = (name: string, oldName?: string) =>
  Deno.env.get(name) ?? (oldName ? Deno.env.get(oldName) : undefined) ?? '';

/// 10-digit Indian mobile number, or null.
export function normaliseMobile(raw: unknown): string | null {
  let d = String(raw ?? '').replace(/\D/g, '');
  if (d.length === 12 && d.startsWith('91')) d = d.slice(2);
  if (d.length === 11 && d.startsWith('0')) d = d.slice(1);
  return /^[6-9]\d{9}$/.test(d) ? d : null;
}

export const loginEmail = (mobile: string) => `91${mobile}@phone.edoxlms.app`;

const strongPassword = (p: string) => p.length >= 8 && /[A-Z]/.test(p) && /[a-z]/.test(p) && /[0-9]/.test(p);
const WEAK = 'Use 8+ characters with upper and lower case letters and a number.';
const BAD_MOBILE = 'Enter a valid 10-digit mobile number.';

/// Administration > Settings > Login.
async function loginSettings() {
  const { data } = await admin.from('app_settings').select('key, value').in('key', ['auth_otp_signup', 'auth_otp_signin']);
  const value = (key: string) => (data ?? []).find((r) => r.key === key)?.value === 'true';
  return { otpSignup: value('auth_otp_signup'), otpSignin: value('auth_otp_signin') };
}

/// How OTPs are sent: WhatsApp when its secrets are set, else SMS, else null (not set up).
function provider(): 'whatsapp' | 'sms' | null {
  if (!env('MSG91_AUTHKEY', 'MSG91_AUTH_KEY')) return null;
  if (env('MSG91_INTEGRATED_NUMBER', 'MSG91_WHATSAPP_NUMBER') && env('MSG91_TEMPLATE_NAME')) return 'whatsapp';
  if (env('MSG91_SMS_TEMPLATE_ID')) return 'sms';
  return null;
}

const hmacKey = crypto.subtle.importKey('raw', new TextEncoder().encode(serviceKey), { name: 'HMAC', hash: 'SHA-256' },
  false, ['sign']);

async function otpHash(mobile: string, purpose: string, code: string): Promise<string> {
  const sig = await crypto.subtle.sign('HMAC', await hmacKey, new TextEncoder().encode(`${mobile}:${purpose}:${code}`));
  return Array.from(new Uint8Array(sig)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

async function accountExists(mobile: string): Promise<boolean> {
  const { data } = await admin.rpc('phone_login_status', { p_mobile: mobile });
  return data === 'password';
}

/// The signed-in user of this request (the app sends its access token), or null.
async function requestUser(req: Request) {
  const token = (req.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, '');
  if (!token) return null;
  const { data } = await admin.auth.getUser(token);
  return data.user ?? null;
}

/// Sends the code with MSG91. The code is never logged.
async function sendCode(mobile: string, code: string): Promise<boolean> {
  const authKey = env('MSG91_AUTHKEY', 'MSG91_AUTH_KEY');
  try {
    let response: Response;
    if (provider() === 'whatsapp') {
      const components: Record<string, unknown> = { body_1: { type: 'text', value: code } };
      if (env('MSG91_TEMPLATE_HAS_BUTTON') === 'true') components.button_1 = { subtype: 'url', type: 'text', value: code };
      const namespace = env('MSG91_TEMPLATE_NAMESPACE');
      response = await fetch(
        env('MSG91_API_URL') || 'https://control.msg91.com/api/v5/whatsapp/whatsapp-outbound-message/bulk/',
        {
          method: 'POST',
          headers: { authkey: authKey, 'Content-Type': 'application/json', accept: 'application/json' },
          body: JSON.stringify({
            integrated_number: env('MSG91_INTEGRATED_NUMBER', 'MSG91_WHATSAPP_NUMBER'),
            content_type: 'template',
            payload: {
              messaging_product: 'whatsapp',
              type: 'template',
              template: {
                name: env('MSG91_TEMPLATE_NAME'),
                language: { code: env('MSG91_LANGUAGE', 'MSG91_TEMPLATE_LANGUAGE') || 'en', policy: 'deterministic' },
                ...(namespace ? { namespace } : {}),
                to_and_components: [{ to: [`91${mobile}`], components }],
              },
            },
          }),
        },
      );
    } else {
      const url = new URL('https://control.msg91.com/api/v5/otp');
      url.searchParams.set('template_id', env('MSG91_SMS_TEMPLATE_ID'));
      url.searchParams.set('mobile', `91${mobile}`);
      url.searchParams.set('otp', code);
      url.searchParams.set('otp_expiry', '5');
      response = await fetch(url, {
        method: 'POST',
        headers: { authkey: authKey, 'Content-Type': 'application/json', accept: 'application/json' },
        body: '{}',
      });
    }
    // MSG91 can answer an error with HTTP 200: {hasError: true} (WhatsApp) or {type: "error"} (SMS).
    const text = await response.text();
    let failed = !response.ok;
    try {
      const body = JSON.parse(text);
      failed ||= body?.hasError === true || body?.type === 'error';
    } catch (_) {
      // not JSON: rely on the HTTP status
    }
    if (failed) console.error('MSG91 error', response.status, text.slice(0, 300));
    return !failed;
  } catch (e) {
    console.error('MSG91 request failed', String(e));
    return false;
  }
}

/// Checks a code without using it up. Returns the code's id, or the error answer.
async function checkCode(mobile: string, purpose: string, otp: unknown): Promise<number | Response> {
  const code = String(otp ?? '').replace(/\D/g, '');
  if (code.length !== 6) return refuse('OTP_INVALID', 'Enter the 6-digit OTP.');
  const { data, error } = await admin.rpc('phone_otp_verify', {
    p_mobile: mobile,
    p_purpose: purpose,
    p_code_hash: await otpHash(mobile, purpose, code),
  });
  if (error) return refuse('ERROR', 'Could not check the OTP. Please try again.', 500);
  switch (data?.status) {
    case 'ok':
      return Number(data.id);
    case 'wrong': {
      const left = Number(data.left ?? 0);
      return refuse('OTP_WRONG', `Wrong OTP. ${left} attempt${left === 1 ? '' : 's'} left.`, 400, { attempts_left: left });
    }
    case 'blocked':
      return refuse('OTP_BLOCKED', 'Too many wrong attempts. Ask for a new OTP.', 429);
    default:
      return refuse('OTP_EXPIRED', 'This OTP has expired. Ask for a new one.');
  }
}

const finishCode = (id: number | null, success: boolean) =>
  id === null ? Promise.resolve() : admin.rpc('phone_otp_finish', { p_id: id, p_success: success }).then(() => {});

/// A session for an account whose password / OTP the server has just checked (one-time link, never sent anywhere).
async function openSession(email: string): Promise<Session | null> {
  const { data, error } = await admin.auth.admin.generateLink({ type: 'magiclink', email });
  const tokenHash = data?.properties?.hashed_token;
  if (error || !tokenHash) {
    console.error('generateLink', error?.message);
    return null;
  }
  const client = createClient(supabaseUrl, anonKey, noSession);
  const { data: verified, error: verifyError } = await client.auth.verifyOtp({ token_hash: tokenHash, type: 'magiclink' });
  if (verifyError) console.error('verifyOtp', verifyError.message);
  return verified?.session ?? null;
}

const sessionAnswer = (session: Session | null) =>
  session
    ? json({ session })
    : refuse('SESSION', 'Your password is saved, but we could not sign you in. Please sign in again.', 500);

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  let b: Record<string, unknown>;
  try {
    b = await req.json();
  } catch (_) {
    return refuse('BAD_REQUEST', 'Invalid request.');
  }
  const action = String(b.action ?? '');
  const settings = await loginSettings();
  const otpOn = settings.otpSignup || settings.otpSignin;

  // ------------------------------------------------------------------ config
  if (action === 'config') {
    return json({ otp_signup: settings.otpSignup, otp_signin: settings.otpSignin, otp_ready: provider() !== null });
  }

  const mobile = normaliseMobile(b.mobile);
  if (!mobile) return refuse('BAD_MOBILE', BAD_MOBILE);
  const password = String(b.password ?? '');

  // ------------------------------------------------------------------ send_otp
  if (action === 'send_otp') {
    const purpose = String(b.purpose ?? '');
    if (!['signup', 'signin', 'reset', 'migrate'].includes(purpose)) return refuse('BAD_REQUEST', 'Invalid request.');
    const needed = purpose === 'signup' ? settings.otpSignup : purpose === 'signin' ? settings.otpSignin : otpOn;
    if (!needed) return refuse('OTP_OFF', 'No OTP is needed right now.', 409);
    if (!provider()) return refuse('OTP_NOT_CONFIGURED', 'OTP is not set up yet. Please contact support.', 503);

    const exists = await accountExists(mobile);
    if (purpose === 'signup' && exists) {
      return refuse('ALREADY_REGISTERED', 'This mobile number is already registered. Sign in instead.', 409);
    }
    if ((purpose === 'signin' || purpose === 'reset') && !exists) {
      return refuse('NOT_FOUND', 'No ID with this mobile number. Create your ID first.', 404);
    }
    if (purpose === 'migrate') {
      if (!(await requestUser(req))) return refuse('NOT_SIGNED_IN', 'Please sign in again.', 401);
      if (exists) return refuse('TAKEN', 'This mobile number is already used by another ID.', 409);
    }

    const code = String(crypto.getRandomValues(new Uint32Array(1))[0] % 1_000_000).padStart(6, '0');
    const { data: claim, error } = await admin.rpc('phone_otp_issue', {
      p_mobile: mobile,
      p_purpose: purpose,
      p_code_hash: await otpHash(mobile, purpose, code),
    });
    if (error) return refuse('ERROR', 'Could not send the OTP. Please try again.', 500);
    if (!claim?.ok) {
      if (claim?.code === 'WAIT') {
        const wait = Number(claim.wait_seconds ?? 30);
        return refuse('WAIT', `Please wait ${wait} seconds before asking for a new OTP.`, 429, { wait_seconds: wait });
      }
      return refuse('TOO_MANY', 'Too many OTP requests. Please try again after an hour.', 429);
    }
    if (!(await sendCode(mobile, code))) {
      await admin.rpc('phone_otp_release', { p_id: claim.id }); // a failed send does not count
      return refuse('SEND_FAILED', 'Could not send the OTP. Please try again.', 502);
    }
    return json({ ok: true, resend_after: 30, expires_in: 300 });
  }

  // ------------------------------------------------------------------ sign_up
  if (action === 'sign_up') {
    const name = String(b.name ?? '').trim().replace(/\s+/g, ' ');
    if (name.length < 2 || name.length > 80) return refuse('BAD_NAME', 'Enter your name.');
    if (!strongPassword(password)) return refuse('WEAK_PASSWORD', WEAK);
    if (await accountExists(mobile)) {
      return refuse('ALREADY_REGISTERED', 'This mobile number is already registered. Sign in instead.', 409);
    }

    let codeId: number | null = null;
    if (settings.otpSignup) {
      const checked = await checkCode(mobile, 'signup', b.otp);
      if (checked instanceof Response) return checked;
      codeId = checked;
    }

    // At most 5 sign-ups an hour from one network address (stored only as a hash).
    const ip = (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim() || 'unknown';
    const { data: allowed } = await admin.rpc('claim_signup_slot', { p_ip_hash: await sha256(`edox-signup:${ip}`) });
    if (allowed !== true) return refuse('TOO_MANY', 'Too many sign-ups. Please wait a while and try again.', 429);

    const { error } = await admin.auth.admin.createUser({
      email: loginEmail(mobile),
      password,
      email_confirm: true,
      user_metadata: { full_name: name, mobile },
    });
    if (error) {
      await finishCode(codeId, false);
      const code = (error as { code?: string }).code ?? '';
      if (code === 'email_exists' || code === 'user_already_exists' || /already/i.test(error.message)) {
        return refuse('ALREADY_REGISTERED', 'This mobile number is already registered. Sign in instead.', 409);
      }
      if (code === 'weak_password') return refuse('WEAK_PASSWORD', WEAK);
      console.error('createUser', code, error.message);
      return refuse('ERROR', 'Could not create your ID. Please try again.', 500);
    }
    await finishCode(codeId, true);
    return sessionAnswer(await openSession(loginEmail(mobile)));
  }

  // ------------------------------------------------------------------ sign_in (OTP on)
  if (action === 'sign_in') {
    if (!settings.otpSignin) return refuse('OTP_OFF', 'Sign in with your mobile number and password.', 409);
    if (!password) return refuse('BAD_PASSWORD', 'Enter your password.');
    const checked = await checkCode(mobile, 'signin', b.otp);
    if (checked instanceof Response) return checked;
    const { data: userId } = await admin.rpc('phone_password_user', { p_mobile: mobile, p_password: password });
    if (!userId) {
      await finishCode(checked, false); // a wrong password counts as an attempt
      return refuse('WRONG_PASSWORD', 'Wrong mobile number or password.');
    }
    await finishCode(checked, true);
    return sessionAnswer(await openSession(loginEmail(mobile)));
  }

  // ------------------------------------------------------------------ reset_password (OTP)
  if (action === 'reset_password') {
    if (!otpOn || !provider()) return refuse('OTP_NOT_CONFIGURED', 'Please contact support to reset your password.', 503);
    if (!strongPassword(password)) return refuse('WEAK_PASSWORD', WEAK);
    const checked = await checkCode(mobile, 'reset', b.otp);
    if (checked instanceof Response) return checked;
    const { data: profile } = await admin.from('profiles').select('id').eq('login_mobile', mobile).maybeSingle();
    if (!profile?.id) {
      await finishCode(checked, false);
      return refuse('NOT_FOUND', 'No ID with this mobile number.', 404);
    }
    const { error } = await admin.auth.admin.updateUserById(profile.id, { password });
    if (error) {
      await finishCode(checked, false);
      if ((error as { code?: string }).code === 'weak_password') return refuse('WEAK_PASSWORD', WEAK);
      console.error('reset password', error.message);
      return refuse('ERROR', 'Could not save the new password. Please try again.', 500);
    }
    await finishCode(checked, true);
    return sessionAnswer(await openSession(loginEmail(mobile)));
  }

  // ------------------------------------------------------------------ migrate (old email account -> phone login)
  if (action === 'migrate') {
    const user = await requestUser(req);
    if (!user) return refuse('NOT_SIGNED_IN', 'Please sign in again.', 401);
    const { data: profile } = await admin.from('profiles').select('login_mobile').eq('id', user.id).maybeSingle();
    if (profile?.login_mobile) return refuse('ALREADY_MOVED', 'Your ID already signs in with a mobile number.', 409);
    if (!strongPassword(password)) return refuse('WEAK_PASSWORD', WEAK);
    if (await accountExists(mobile)) return refuse('TAKEN', 'This mobile number is already used by another ID.', 409);

    let codeId: number | null = null;
    if (otpOn) {
      if (!provider()) return refuse('OTP_NOT_CONFIGURED', 'OTP is not set up yet. Please contact support.', 503);
      const checked = await checkCode(mobile, 'migrate', b.otp);
      if (checked instanceof Response) return checked;
      codeId = checked;
    }

    const { error } = await admin.auth.admin.updateUserById(user.id, {
      email: loginEmail(mobile),
      password,
      email_confirm: true,
      user_metadata: { ...(user.user_metadata ?? {}), mobile },
    });
    if (error) {
      await finishCode(codeId, false);
      const code = (error as { code?: string }).code ?? '';
      if (code === 'email_exists' || /already/i.test(error.message)) {
        return refuse('TAKEN', 'This mobile number is already used by another ID.', 409);
      }
      if (code === 'weak_password') return refuse('WEAK_PASSWORD', WEAK);
      console.error('migrate', code, error.message);
      return refuse('ERROR', 'Could not move your ID. Please try again.', 500);
    }
    await admin.rpc('link_phone_login', { p_user: user.id });
    await finishCode(codeId, true);
    return json({ ok: true, mobile });
  }

  return refuse('BAD_REQUEST', 'Invalid request.');
});
