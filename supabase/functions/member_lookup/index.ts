// member_lookup: for the EDOX student app (separate project). Given a student's verified email, returns the
// libraries where that email is a member (library, member name, valid until, active today). The member's email is
// their identity across both apps. Called server to server with the shared API key.
//
// Body: { email }        Secret: EDOX_APP_API_KEY
import { createClient } from 'jsr:@supabase/supabase-js@2';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

const safeEqual = (a: string, b: string) => {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
};

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  const apiKey = Deno.env.get('EDOX_APP_API_KEY');
  if (!apiKey) return json({ error: 'Not set up yet.' }, 503);
  if (!safeEqual(req.headers.get('x-edox-api-key') ?? '', apiKey)) return json({ error: 'Not allowed.' }, 401);

  let email = '';
  try {
    email = String((await req.json()).email ?? '').trim().toLowerCase();
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json({ error: 'Invalid email.' }, 400);

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data, error } = await admin.rpc('memberships_for_email', { p_email: email });
  if (error) return json({ error: 'Could not look up memberships.' }, 500);
  return json({ email, memberships: data ?? [] });
});
