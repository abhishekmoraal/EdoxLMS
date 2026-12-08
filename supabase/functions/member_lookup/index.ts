// member_lookup: for the EDOX student app (separate project). Given a student's verified email, returns the
// libraries where that email is a member (library, member name, valid until, active today). Members can also be
// matched by their mobile number (unique per library), which the Member App uses. Called server to server with the
// shared API key.
//
// Body: { email } or { mobile }     Secret: EDOX_APP_API_KEY
// Answer: { email, memberships } or { mobile, memberships }; each membership also has `mobile` and `email` (may be null).
import { createClient } from 'jsr:@supabase/supabase-js@2';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

const safeEqual = (a: string, b: string) => {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
};

/// 10-digit Indian mobile number, or null.
const normaliseMobile = (raw: unknown): string | null => {
  let d = String(raw ?? '').replace(/\D/g, '');
  if (d.length === 12 && d.startsWith('91')) d = d.slice(2);
  if (d.length === 11 && d.startsWith('0')) d = d.slice(1);
  return /^[6-9]\d{9}$/.test(d) ? d : null;
};

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  const apiKey = Deno.env.get('EDOX_APP_API_KEY');
  if (!apiKey) return json({ error: 'Not set up yet.' }, 503);
  if (!safeEqual(req.headers.get('x-edox-api-key') ?? '', apiKey)) return json({ error: 'Not allowed.' }, 401);

  let b: Record<string, unknown>;
  try {
    b = await req.json();
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  if (b.mobile != null && b.mobile !== '') {
    const mobile = normaliseMobile(b.mobile);
    if (!mobile) return json({ error: 'Invalid mobile.' }, 400);
    const { data, error } = await admin.rpc('memberships_for_mobile', { p_mobile: mobile });
    if (error) return json({ error: 'Could not look up memberships.' }, 500);
    return json({ mobile, memberships: data ?? [] });
  }

  const email = String(b.email ?? '').trim().toLowerCase();
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json({ error: 'Invalid email.' }, 400);
  const { data, error } = await admin.rpc('memberships_for_email', { p_email: email });
  if (error) return json({ error: 'Could not look up memberships.' }, 500);
  return json({ email, memberships: data ?? [] });
});
