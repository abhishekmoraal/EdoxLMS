// Razorpay webhook: the final source of truth for subscription payments.
// Razorpay dashboard > Webhooks: URL https://<project>.supabase.co/functions/v1/razorpay-webhook,
// events payment.captured, payment.failed (order.paid also works).
// Secret: RAZORPAY_WEBHOOK_SECRET (the secret typed when creating the webhook).
//
// Only a signed payment.captured applies an order (extend the plan, add seats, schedule or apply an upgrade).
// It is idempotent: an order is applied once and a Razorpay payment id is used for one order only, so retries and
// duplicate events change nothing.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const reply = (status = 200, message = 'ok') => new Response(message, { status });

const toHex = (buffer: ArrayBuffer) =>
  Array.from(new Uint8Array(buffer)).map((b) => b.toString(16).padStart(2, '0')).join('');
const safeEqual = (a: string, b: string) => {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
};

Deno.serve(async (req) => {
  if (req.method !== 'POST') return reply(405, 'Method not allowed');
  const secret = Deno.env.get('RAZORPAY_WEBHOOK_SECRET');
  if (!secret) return reply(500, 'Webhook secret missing');

  const body = await req.text();
  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  );
  const expected = toHex(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(body)));
  if (!safeEqual(expected, req.headers.get('x-razorpay-signature') ?? '')) return reply(401, 'Bad signature');

  const event = JSON.parse(body);
  const payment = event?.payload?.payment?.entity;
  if (!payment || !['payment.captured', 'order.paid', 'payment.failed'].includes(event.event)) {
    return reply(200, 'ignored'); // other events (refunds, old payment links) need nothing here
  }

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: order } = await admin.from('subscription_orders').select('id, status')
    .eq('razorpay_order_id', payment.order_id ?? '').maybeSingle();
  if (!order) return reply(200, 'unknown order');

  if (event.event === 'payment.failed') {
    await admin.rpc('fail_subscription_order', {
      p_order: order.id,
      p_reason: payment.error_description ?? payment.error_reason ?? 'Payment failed',
    });
    return reply();
  }

  if (payment.status !== 'captured') return reply(200, 'not captured');
  const { data: result, error } = await admin.rpc('apply_subscription_order', {
    p_order: order.id,
    p_payment_id: payment.id,
    p_amount_paise: Number(payment.amount),
  });
  if (error) {
    if (error.message.startsWith('AMOUNT_MISMATCH')) {
      console.error(error.message);
      await admin.rpc('fail_subscription_order', { p_order: order.id, p_reason: 'Amount mismatch' });
      return reply(200, 'amount mismatch'); // never apply; no retry
    }
    console.error('apply_subscription_order failed', error.message);
    return reply(500, 'Could not apply payment'); // Razorpay retries
  }
  console.log('applied', order.id, JSON.stringify(result));
  return reply();
});
