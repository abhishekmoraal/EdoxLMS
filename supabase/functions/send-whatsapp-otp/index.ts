// Supabase Auth "Send SMS" hook: delivers the login OTP on WhatsApp through MSG91.
//
// Secrets (Supabase dashboard > Edge Functions > Secrets):
//   SEND_SMS_HOOK_SECRET      the secret shown when the Send SMS hook is created ("v1,whsec_...")
//   MSG91_AUTH_KEY            MSG91 auth key
//   MSG91_WHATSAPP_NUMBER     your integrated WhatsApp number in MSG91 (e.g. 919xxxxxxxxx)
//   MSG91_TEMPLATE_NAME       approved WhatsApp authentication template, with the OTP as body variable 1
//   MSG91_TEMPLATE_NAMESPACE  template namespace from MSG91
//   MSG91_TEMPLATE_LANGUAGE   optional, default "en"
//   MSG91_TEMPLATE_HAS_BUTTON optional, "true" when the template has a copy-code / URL button for the OTP
//
// Check the request body against your template in the MSG91 panel; MSG91 shows the exact JSON for each template.
import { Webhook } from 'https://esm.sh/standardwebhooks@1.0.0';

const MSG91_URL = 'https://api.msg91.com/api/v5/whatsapp/whatsapp-outbound-message/bulk/';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

const hookError = (status: number, message: string) => json({ error: { http_code: status, message } }, status);

Deno.serve(async (req) => {
  const payload = await req.text();
  const secret = (Deno.env.get('SEND_SMS_HOOK_SECRET') ?? '').replace('v1,whsec_', '');

  let phone: string;
  let otp: string;
  try {
    const event = new Webhook(secret).verify(payload, Object.fromEntries(req.headers)) as {
      user: { phone: string };
      sms: { otp: string };
    };
    phone = event.user.phone.replace(/\D/g, '');
    otp = event.sms.otp;
  } catch (_) {
    return hookError(401, 'Invalid hook signature.');
  }

  const authKey = Deno.env.get('MSG91_AUTH_KEY');
  const number = Deno.env.get('MSG91_WHATSAPP_NUMBER');
  const templateName = Deno.env.get('MSG91_TEMPLATE_NAME');
  const namespace = Deno.env.get('MSG91_TEMPLATE_NAMESPACE');
  if (!authKey || !number || !templateName) {
    console.error('MSG91 secrets are missing');
    return hookError(500, 'WhatsApp OTP is not configured yet.');
  }

  const components: Record<string, unknown> = { body_1: { type: 'text', value: otp } };
  if (Deno.env.get('MSG91_TEMPLATE_HAS_BUTTON') === 'true') {
    components.button_1 = { subtype: 'url', type: 'text', value: otp };
  }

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
          language: { code: Deno.env.get('MSG91_TEMPLATE_LANGUAGE') ?? 'en', policy: 'deterministic' },
          namespace,
          to_and_components: [{ to: [phone], components }],
        },
      },
    }),
  });

  if (!response.ok) {
    console.error('MSG91 error', response.status, await response.text());
    return hookError(502, 'Could not send the WhatsApp OTP. Please try again.');
  }
  return json({});
});
