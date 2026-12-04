// create_web_handoff: "Payment on web" from the Android / iOS app. Returns <web>/#/pay?token=<token>: a random
// one-time token tied to this user, this library and what they want to pay for, valid 2 minutes. Only its SHA-256
// hash is stored (web_handoff_tokens). The real session or refresh token never goes into the URL.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

const base64Url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const sha256 = async (text: string) =>
  Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))))
    .map((b) => b.toString(16).padStart(2, '0')).join('');

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  let body: { library_id?: string; intent?: Record<string, unknown> };
  try {
    body = await req.json();
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }

  const user = createClient(Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_ANON_KEY') ?? Deno.env.get('SUPABASE_PUBLISHABLE_KEY')!,
    { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } } });
  const { data: auth } = await user.auth.getUser();
  if (!auth?.user) return json({ error: 'Sign in first.' }, 401);
  // Only the owner pays for a library.
  const { data: library } = await user.from('libraries').select('id, owner_id')
    .eq('id', body.library_id ?? '').maybeSingle();
  if (!library || library.owner_id !== auth.user.id) return json({ error: 'Only the library owner can pay.' }, 403);

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: setting } = await admin.from('app_settings').select('value').eq('key', 'web_app_url').maybeSingle();
  const web = (setting?.value ?? '').trim().replace(/\/+$/, '');
  if (!web) return json({ error: 'The EDOX website address is not set yet. Please contact support.' }, 503);

  // Only plain intent values are kept (what to pay for); the server prices it again on the website.
  const intent = body.intent ?? {};
  const clean = {
    type: typeof intent.type === 'string' ? intent.type : null,
    plan_id: typeof intent.plan_id === 'string' ? intent.plan_id : null,
    months: typeof intent.months === 'number' ? intent.months : null,
    seats: typeof intent.seats === 'number' ? intent.seats : null,
  };

  const token = base64Url(crypto.getRandomValues(new Uint8Array(32)));
  const expiresAt = new Date(Date.now() + 2 * 60 * 1000).toISOString();
  const { error } = await admin.from('web_handoff_tokens').insert({
    token_hash: await sha256(token),
    user_id: auth.user.id,
    library_id: library.id,
    intent: clean,
    expires_at: expiresAt,
  });
  if (error) return json({ error: 'Could not open the payment page.' }, 500);
  // The web app uses hash URLs (works on any static host).
  return json({ url: `${web}/#/pay?token=${token}`, expires_at: expiresAt });
});
