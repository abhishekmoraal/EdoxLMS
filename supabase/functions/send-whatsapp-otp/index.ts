// Supabase Auth "Send SMS" hook: Supabase creates the login OTP and calls this function, which sends it on WhatsApp
// through MSG91 (approved Authentication template). The OTP is never stored or logged here.
//
// Secrets (Supabase dashboard > Edge Functions > Secrets; never in the app):
//   SEND_SMS_HOOK_SECRET        the secret shown when the Send SMS hook is created ("v1,whsec_...")
//   MSG91_AUTHKEY               MSG91 auth key
//   MSG91_INTEGRATED_NUMBER     your WhatsApp number integrated in MSG91, e.g. 919xxxxxxxxx
//   MSG91_TEMPLATE_NAME         approved Authentication template; the OTP is body variable 1
//   MSG91_TEMPLATE_NAMESPACE    template namespace (sent only when set)
//   MSG91_LANGUAGE              optional, default "en"
//   MSG91_TEMPLATE_HAS_BUTTON   optional, "true" when the template has a copy-code button (it gets the OTP too)
//   MSG91_API_URL               optional, default https://control.msg91.com/api/v5/whatsapp/whatsapp-outbound-message/bulk/
//
// Limits: 1 OTP per number per 60 seconds and 5 per hour (public.claim_otp_send).
import { createClient } from 'jsr:@supabase/supabase-js@2';
import { Webhook } from 'https://esm.sh/standardwebhooks@1.0.0';

const env = (name: string, oldName?: string) => Deno.env.get(name) ?? (oldName ? Deno.env.get(oldName) : undefined);

const MSG91_URL = env('MSG91_API_URL') ?? 'https://control.msg91.com/api/v5/whatsapp/whatsapp-outbound-message/bulk/';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

/// Error in the format Supabase Auth expects from a hook; its message reaches the app.
const hookError = (status: number, message: string) => json({ error: { http_code: status, message } }, status);

/// 91XXXXXXXXXX (no + or spaces). Null when it is not an Indian mobile number.
export function normalisePhone(raw: string): string | null {
  let digits = raw.replace(/\D/g, '');
  if (digits.length === 11 && digits.startsWith('0')) digits = digits.slice(1);
  if (digits.length === 10) digits = `91${digits}`;
  return /^91[6-9]\d{9}$/.test(digits) ? digits : null;
}

Deno.serve(async (req) => {
  // 1. Only Supabase Auth may call this: check the standard-webhooks signature.
  const payload = await req.text();
  const secret = (Deno.env.get('SEND_SMS_HOOK_SECRET') ?? '').replace('v1,whsec_', '');
  if (!secret) {
    // Without the secret no request can be trusted.
    console.error('SEND_SMS_HOOK_SECRET is missing');
    return hookError(401, 'Invalid hook signature.');
  }
  let rawPhone: string;
  let otp: string;
  try {
    const event = new Webhook(secret).verify(payload, Object.fromEntries(req.headers)) as {
      user: { phone: string };
      sms: { otp: string };
    };
    rawPhone = event.user.phone;
    otp = event.sms.otp;
  } catch (_) {
    return hookError(401, 'Invalid hook signature.');
  }

  const phone = normalisePhone(rawPhone);
  if (!phone) return hookError(400, 'Enter a valid 10-digit Indian mobile number.');

  const authKey = env('MSG91_AUTHKEY', 'MSG91_AUTH_KEY');
  const number = env('MSG91_INTEGRATED_NUMBER', 'MSG91_WHATSAPP_NUMBER');
  const templateName = env('MSG91_TEMPLATE_NAME');
  const namespace = env('MSG91_TEMPLATE_NAMESPACE');
  if (!authKey || !number || !templateName) {
    console.error('MSG91 secrets are missing');
    return hookError(500, 'Could not send OTP, try again.');
  }

  // 2. Rate limit: 1 per 60 seconds, 5 per hour.
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: claim, error: claimError } = await admin.rpc('claim_otp_send', { p_phone: phone });
  if (claimError) {
    console.error('claim_otp_send failed', claimError.message);
    return hookError(500, 'Could not send OTP, try again.');
  }
  if (!claim?.ok) return hookError(429, claim?.message ?? 'Too many OTP requests. Please try again later.');

  // 3. Send the approved template with the OTP as body variable 1 (and the copy-code button, if any).
  const components: Record<string, unknown> = { body_1: { type: 'text', value: otp } };
  if (env('MSG91_TEMPLATE_HAS_BUTTON') === 'true') {
    components.button_1 = { subtype: 'url', type: 'text', value: otp };
  }
  let sent = false;
  try {
    const response = await fetch(MSG91_URL, {
      method: 'POST',
      headers: { authkey: authKey, 'Content-Type': 'application/json', accept: 'application/json' },
      body: JSON.stringify({
        integrated_number: number,
        content_type: 'template',
        payload: {
          messaging_product: 'whatsapp',
          type: 'template',
          template: {
            name: templateName,
            language: { code: env('MSG91_LANGUAGE', 'MSG91_TEMPLATE_LANGUAGE') ?? 'en', policy: 'deterministic' },
            ...(namespace ? { namespace } : {}),
            to_and_components: [{ to: [phone], components }],
          },
        },
      }),
    });
    // MSG91 answers {status, hasError, data, errors, request_id}; an error can also come with HTTP 200.
    const text = await response.text();
    let hasError = !response.ok;
    try {
      hasError ||= JSON.parse(text)?.hasError === true;
    } catch (_) {
      // not JSON: rely on the HTTP status
    }
    // Logged without the OTP (MSG91's reply does not contain it).
    if (hasError) console.error('MSG91 error', response.status, text.slice(0, 500));
    sent = !hasError;
  } catch (e) {
    console.error('MSG91 request failed', String(e));
  }

  if (!sent) {
    await admin.rpc('release_otp_send', { p_id: claim.id }); // a failed send does not count
    return hookError(502, 'Could not send OTP, try again.');
  }
  return json({});
});
