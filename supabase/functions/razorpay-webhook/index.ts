// Razorpay webhook: when a subscription Payment Link is paid, extends the library's access.
// Razorpay dashboard > Webhooks: URL https://<project>.supabase.co/functions/v1/razorpay-webhook,
// events payment_link.paid, payment_link.cancelled, payment_link.expired.
// Secret: RAZORPAY_WEBHOOK_SECRET (the secret typed when creating the webhook).
import { createClient } from 'jsr:@supabase/supabase-js@2';

const ok = (status = 200, message = 'ok') => new Response(message, { status });

const toHex = (buffer: ArrayBuffer) =>
  Array.from(new Uint8Array(buffer)).map((b) => b.toString(16).padStart(2, '0')).join('');

const safeEqual = (a: string, b: string) => {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
};

Deno.serve(async (req) => {
  if (req.method !== 'POST') return ok(405, 'Method not allowed');
  const secret = Deno.env.get('RAZORPAY_WEBHOOK_SECRET');
  if (!secret) return ok(500, 'Webhook secret missing');

  const body = await req.text();
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  );
  const expected = toHex(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(body)));
  if (!safeEqual(expected, req.headers.get('x-razorpay-signature') ?? '')) return ok(401, 'Bad signature');

  const event = JSON.parse(body);
  const link = event?.payload?.payment_link?.entity;
  if (!link) return ok(); // not a payment link event

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const paymentId = link.reference_id ?? link.notes?.payment_id;
  const { data: row } = await admin.from('platform_payments')
    .select('id, amount, status, razorpay_payment_link_id').eq('id', paymentId).maybeSingle();
  if (!row || row.razorpay_payment_link_id !== link.id) return ok(400, 'Unknown payment');

  if (event.event === 'payment_link.paid') {
    if (Math.round(Number(row.amount) * 100) !== Number(link.amount_paid)) {
      console.error('Amount mismatch', row.id, row.amount, link.amount_paid);
      return ok(400, 'Amount mismatch');
    }
    const { error } = await admin.rpc('apply_platform_payment', {
      p_payment: row.id,
      p_razorpay_payment_id: event?.payload?.payment?.entity?.id ?? null,
    });
    if (error) {
      console.error('apply_platform_payment failed', error.message);
      return ok(500, 'Could not apply payment'); // Razorpay retries
    }
  } else if ((event.event === 'payment_link.cancelled' || event.event === 'payment_link.expired') &&
    row.status === 'created') {
    await admin.from('platform_payments').update({ status: 'cancelled' }).eq('id', row.id);
  }
  return ok();
});
