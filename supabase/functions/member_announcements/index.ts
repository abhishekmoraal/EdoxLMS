// member_announcements: for the EDOX Member App (separate project). Its server polls this with the time it last saw
// and notifies each library's members of new announcements. Read-only, called server to server with the shared API
// key (header x-edox-api-key, checked in constant time), like member_lookup and attendance_scan. Deployed with
// verify_jwt off; the service role is used here on the server only.
//
// Body:   { since }   ISO time (required)                                   Secret: EDOX_APP_API_KEY
// Answer: { announcements: [{ id, library_id, library_name, message, created_at }] }
//         created after `since`, oldest first, at most 500 (if 500 come back, call again with the last created_at).
//         Suspended libraries are skipped. No member data is ever returned.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

const safeEqual = (a: string, b: string) => {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
};

const LIMIT = 500;

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  const apiKey = Deno.env.get('EDOX_APP_API_KEY');
  if (!apiKey) return json({ error: 'Not set up yet.' }, 503);
  if (!safeEqual(req.headers.get('x-edox-api-key') ?? '', apiKey)) return json({ error: 'Not allowed.' }, 401);

  let since = '';
  try {
    const raw = (await req.json()).since;
    const parsed = new Date(String(raw ?? ''));
    if (raw === undefined || raw === null || raw === '' || Number.isNaN(parsed.getTime())) {
      return json({ error: 'Send since as an ISO time, like 2026-12-01T00:00:00Z.' }, 400);
    }
    since = parsed.toISOString();
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data, error } = await admin.rpc('announcements_since', { p_since: since, p_limit: LIMIT });
  if (error) return json({ error: 'Could not load announcements.' }, 500);
  return json({ announcements: data ?? [] });
});
