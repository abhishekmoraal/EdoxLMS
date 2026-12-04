// member_announcements: for the EDOX member app (separate project). Its server polls this every few minutes with
// the time it last saw and pushes each new library announcement to that library's members. Called server to server
// with the shared API key, like member_lookup and attendance_scan.
//
// Body: { since }   (ISO time; optional; at most 30 days back)        Secret: EDOX_APP_API_KEY
// Answer: { announcements: [{ id, library_id, library_name, message, created_at }], has_more }
//   oldest first, at most 500; when has_more is true, call again with since = the last created_at.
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

  let since: string | null = null;
  try {
    const raw = (await req.json()).since;
    if (raw !== undefined && raw !== null && raw !== '') {
      const parsed = new Date(String(raw));
      if (Number.isNaN(parsed.getTime())) return json({ error: 'Invalid since: use an ISO time.' }, 400);
      since = parsed.toISOString();
    }
  } catch (_) {
    return json({ error: 'Invalid request.' }, 400);
  }

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  // A full page may have more after it (the next call then returns the rest, or nothing).
  const { data, error } = await admin.rpc('announcements_since', { p_since: since, p_limit: LIMIT });
  if (error) return json({ error: 'Could not load announcements.' }, 500);
  const announcements = (data ?? []) as unknown[];
  return json({ announcements, has_more: announcements.length >= LIMIT });
});
