// create_order: prices a subscription payment on the server (plan after trial, renewal, extra seats, upgrade next
// cycle, upgrade now), saves it in subscription_orders (status "created"), creates the Razorpay order and returns
// what Razorpay Checkout needs. The amount always comes from the database, never from the app.
//
// Secrets: RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET (test keys now; live keys to go live).
import { createClient } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? Deno.env.get('SUPABASE_PUBLISHABLE_KEY')!;
const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

/** Database errors start with a code the app understands. */
function errorResponse(message: string) {
  if (message.startsWith('PAYMENTS_OFF')) return json({ code: 'payments_off', error: message.slice(14) }, 403);
  if (message.startsWith('PAY_ON_WEB')) return json({ code: 'pay_on_web', error: message.slice(12) }, 409);
  return json({ code: 'refused', error: message }, 400);
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  let body: { library_id?: string; type?: string; plan_id?: string; months?: number; seats?: number; platform?: string };
  try {
    body = await req.json();
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }

  // As the signed-in owner: the database checks ownership, the payment mode and prices the order.
  const user = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
  });
  const { data: order, error } = await user.rpc('create_subscription_order', {
    p_library: body.library_id,
    p_type: body.type,
    p_plan: body.plan_id ?? null,
    p_months: body.months ?? null,
    p_seats: body.seats ?? null,
    p_platform: body.platform ?? 'web',
  });
  if (error || !order) return errorResponse(error?.message ?? 'Could not create the order.');

  const admin = createClient(supabaseUrl, serviceKey);
  const amountPaise = Math.round(Number(order.amount) * 100);

  // Nothing to pay (for example a free extra seat): applied at once.
  if (amountPaise === 0) {
    const { data: applied, error: applyError } = await admin.rpc('apply_subscription_order', {
      p_order: order.order_id,
    });
    if (applyError) return json({ error: 'Could not apply the order.' }, 500);
    return json({ ...order, paid: true, result: applied });
  }

  const keyId = Deno.env.get('RAZORPAY_KEY_ID');
  const keySecret = Deno.env.get('RAZORPAY_KEY_SECRET');
  if (!keyId || !keySecret) {
    await admin.rpc('fail_subscription_order', { p_order: order.order_id, p_reason: 'Razorpay is not configured' });
    return json({ error: 'Online payments are not set up yet. Please contact EDOX support.' }, 503);
  }

  const description = order.type === 'extra_seats'
    ? `${order.seats} extra seat(s) - ${order.library_name}`
    : `${order.plan_name} - ${order.months} month(s) - ${order.library_name}`;
  const response = await fetch('https://api.razorpay.com/v1/orders', {
    method: 'POST',
    headers: { Authorization: `Basic ${btoa(`${keyId}:${keySecret}`)}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      amount: amountPaise,
      currency: 'INR',
      receipt: String(order.order_id).slice(0, 40),
      notes: { order_id: order.order_id, library_id: body.library_id, type: order.type },
    }),
  });
  const razorpayOrder = await response.json();
  if (!response.ok) {
    console.error('Razorpay order error', response.status, JSON.stringify(razorpayOrder));
    await admin.rpc('fail_subscription_order', {
      p_order: order.order_id,
      p_reason: razorpayOrder?.error?.description ?? 'Razorpay error',
    });
    return json({ error: 'Could not start the payment. Please try again.' }, 502);
  }
  await admin.rpc('set_order_razorpay_order', { p_order: order.order_id, p_razorpay_order: razorpayOrder.id });

  return json({
    ...order,
    razorpay_order_id: razorpayOrder.id,
    amount_paise: amountPaise,
    currency: 'INR',
    key_id: keyId, // the public key id only; the secret never leaves the server
    name: 'EDOX Library',
    description: description.slice(0, 250),
    prefill: order.phone ? { contact: `+${order.phone}` } : {},
  });
});
