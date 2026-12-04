// verify_payment: checks the signature Razorpay Checkout returns (razorpay_order_id | razorpay_payment_id, signed
// with the key secret) so the app can show "Payment received, confirming" at once. It does NOT apply anything:
// only the razorpay-webhook (payment.captured) marks the order paid and changes the subscription.
//
// Secret: RAZORPAY_KEY_SECRET.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

const toHex = (buffer: ArrayBuffer) =>
  Array.from(new Uint8Array(buffer)).map((b) => b.toString(16).padStart(2, '0')).join('');
const safeEqual = (a: string, b: string) => {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
};

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  const secret = Deno.env.get('RAZORPAY_KEY_SECRET');
  if (!secret) return json({ error: 'Payments are not set up.' }, 503);

  let body: { order_id?: string; razorpay_order_id?: string; razorpay_payment_id?: string; razorpay_signature?: string };
  try {
    body = await req.json();
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }

  // The order must belong to the signed-in owner (row level security on subscription_orders).
  const user = createClient(Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_ANON_KEY') ?? Deno.env.get('SUPABASE_PUBLISHABLE_KEY')!,
    { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } } });
  const { data: order } = await user.from('subscription_orders')
    .select('id, status, razorpay_order_id').eq('id', body.order_id ?? '').maybeSingle();
  if (!order || !order.razorpay_order_id || order.razorpay_order_id !== body.razorpay_order_id) {
    return json({ error: 'Unknown order.' }, 404);
  }

  const key = await crypto.subtle.importKey(
    'raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign'],
  );
  const expected = toHex(await crypto.subtle.sign('HMAC', key,
    new TextEncoder().encode(`${body.razorpay_order_id}|${body.razorpay_payment_id}`)));
  if (!safeEqual(expected, body.razorpay_signature ?? '')) return json({ verified: false, error: 'Bad signature.' }, 400);

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  await admin.rpc('mark_order_verified', { p_order: order.id, p_payment_id: body.razorpay_payment_id });
  const { data: now } = await admin.from('subscription_orders').select('status').eq('id', order.id).maybeSingle();
  return json({ verified: true, status: now?.status ?? 'verified' });
});
