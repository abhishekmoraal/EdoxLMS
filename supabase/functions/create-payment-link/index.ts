// Creates a Razorpay Payment Link for a library subscription and returns its URL.
// The app opens the link; the razorpay-webhook function extends access once it is paid.
//
// Secrets: RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET, optional PAYMENT_CALLBACK_URL (page to return to after paying).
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

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  let body: { library_id?: string; plan_id?: string; months?: number; seats?: number | null };
  try {
    body = await req.json();
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }

  // Price and record the payment as the signed-in owner (the database checks ownership and price).
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
  });
  const { data: prepared, error } = await userClient.rpc('prepare_platform_payment', {
    p_library: body.library_id,
    p_plan: body.plan_id,
    p_months: body.months,
    p_seats: body.seats ?? null,
  });
  if (error || !prepared) return json({ error: error?.message ?? 'Could not prepare the payment.' }, 400);

  const admin = createClient(supabaseUrl, serviceKey);

  // Free plans need no payment.
  if (Number(prepared.amount) === 0) {
    const { error: applyError } = await admin.rpc('apply_platform_payment', { p_payment: prepared.payment_id });
    if (applyError) return json({ error: 'Could not activate the plan.' }, 500);
    return json({ payment_id: prepared.payment_id, paid: true });
  }

  const keyId = Deno.env.get('RAZORPAY_KEY_ID');
  const keySecret = Deno.env.get('RAZORPAY_KEY_SECRET');
  if (!keyId || !keySecret) {
    await admin.from('platform_payments').update({ status: 'failed', note: 'Razorpay not configured' })
      .eq('id', prepared.payment_id);
    return json({ error: 'Online payments are not set up yet. Please contact EDOX support.' }, 503);
  }

  const callbackUrl = Deno.env.get('PAYMENT_CALLBACK_URL');
  const response = await fetch('https://api.razorpay.com/v1/payment_links', {
    method: 'POST',
    headers: { Authorization: `Basic ${btoa(`${keyId}:${keySecret}`)}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      amount: Math.round(Number(prepared.amount) * 100),
      currency: 'INR',
      accept_partial: false,
      reference_id: prepared.payment_id,
      description: `${prepared.plan_name} - ${prepared.months} month(s) - ${prepared.library_name}`.slice(0, 250),
      customer: prepared.phone ? { contact: `+${prepared.phone}` } : undefined,
      notify: { sms: false, email: false },
      reminder_enable: false,
      notes: { payment_id: prepared.payment_id, library_id: body.library_id },
      ...(callbackUrl ? { callback_url: callbackUrl, callback_method: 'get' } : {}),
    }),
  });
  const link = await response.json();
  if (!response.ok) {
    console.error('Razorpay error', response.status, JSON.stringify(link));
    await admin.from('platform_payments').update({ status: 'failed', note: link?.error?.description ?? 'Razorpay error' })
      .eq('id', prepared.payment_id);
    return json({ error: 'Could not start the payment. Please try again.' }, 502);
  }

  await admin.from('platform_payments').update({ razorpay_payment_link_id: link.id }).eq('id', prepared.payment_id);
  return json({ payment_id: prepared.payment_id, url: link.short_url, amount: prepared.amount });
});
