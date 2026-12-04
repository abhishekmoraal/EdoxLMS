// cancel_plan_change: the owner cancels an upgrade scheduled for the next cycle before it starts. A paid one is
// refunded in full through Razorpay (nothing of it was used yet).
//
// Secrets: RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  let body: { change_id?: string };
  try {
    body = await req.json();
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }

  const user = createClient(Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_ANON_KEY') ?? Deno.env.get('SUPABASE_PUBLISHABLE_KEY')!,
    { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } } });
  const { data: cancelled, error } = await user.rpc('cancel_scheduled_plan_change', { p_change: body.change_id });
  if (error || !cancelled) return json({ error: error?.message ?? 'Could not cancel.' }, 400);
  if (!cancelled.refund) return json({ cancelled: true, refunded: false });

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const keyId = Deno.env.get('RAZORPAY_KEY_ID');
  const keySecret = Deno.env.get('RAZORPAY_KEY_SECRET');
  if (!keyId || !keySecret) {
    return json({ cancelled: true, refunded: false, message: 'Cancelled. EDOX support will refund the payment.' });
  }
  const response = await fetch(`https://api.razorpay.com/v1/payments/${cancelled.razorpay_payment_id}/refund`, {
    method: 'POST',
    headers: { Authorization: `Basic ${btoa(`${keyId}:${keySecret}`)}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ notes: { order_id: cancelled.order_id, reason: 'Scheduled plan change cancelled' } }),
  });
  const refund = await response.json();
  if (!response.ok) {
    // The order stays "refund_pending" and shows in Administration, so it can be refunded by hand.
    console.error('Razorpay refund error', response.status, JSON.stringify(refund));
    return json({ cancelled: true, refunded: false, message: 'Cancelled. EDOX support will refund the payment.' });
  }
  await admin.rpc('mark_order_refunded', { p_order: cancelled.order_id, p_refund_id: refund.id });
  return json({ cancelled: true, refunded: true, amount: cancelled.amount });
});
