// member_attendance_history: for the EDOX Member App (separate project). A member's past visits (date, in, out,
// time spent), read-only. Called server to server with the shared API key (header x-edox-api-key, checked in
// constant time), like member_lookup and attendance_scan; deployed with verify_jwt off; the service role is used here
// on the server only. EdoxMember fills `email` / `mobile` from the member's verified login, never from the app.
//
// Body:   { email | mobile, library_id?, from?, to?, limit?, before? }          Secret: EDOX_APP_API_KEY
//         (mobile wins when both are sent)
//         from / to: dates (India time), default the last 30 days; limit: default 50, max 100;
//         before: the check_in_at of the last row already shown (paging).
// Answer: { attendance: [{ id, library_id, library_name, date, check_in_at, check_out_at, duration_minutes,
//           status, mobile }], has_more }   newest first; check_out_at / duration_minutes null until the OUT QR is scanned;
//           status is always "present" (LMS stores visits, not absences or leave).
// Errors: 400 invalid input, 401 wrong key, 404 { error: "MEMBER_NOT_FOUND" }, 503 key not set.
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

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const isDate = (v: string) => DATE.test(v) && !Number.isNaN(new Date(`${v}T00:00:00Z`).getTime());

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

  const email = String(b.email ?? '').trim().toLowerCase();
  const hasMobile = b.mobile != null && b.mobile !== '';
  const mobile = hasMobile ? normaliseMobile(b.mobile) : null;
  if (hasMobile && !mobile) return json({ error: 'Invalid mobile.' }, 400);
  if (!hasMobile && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return json({ error: 'Invalid email.' }, 400);

  const libraryId = b.library_id == null || b.library_id === '' ? null : String(b.library_id);
  if (libraryId !== null && !UUID.test(libraryId)) return json({ error: 'Invalid library_id.' }, 400);

  const from = b.from == null || b.from === '' ? null : String(b.from);
  const to = b.to == null || b.to === '' ? null : String(b.to);
  if ((from !== null && !isDate(from)) || (to !== null && !isDate(to))) {
    return json({ error: 'Send from / to as dates, like 2026-11-01.' }, 400);
  }
  if (from !== null && to !== null && from > to) return json({ error: 'from must be on or before to.' }, 400);

  let limit = 50;
  if (b.limit != null && b.limit !== '') {
    limit = Number(b.limit);
    if (!Number.isInteger(limit) || limit < 1) return json({ error: 'limit must be a whole number from 1.' }, 400);
    limit = Math.min(limit, 100);
  }

  let before: string | null = null;
  if (b.before != null && b.before !== '') {
    const parsed = new Date(String(b.before));
    if (Number.isNaN(parsed.getTime())) return json({ error: 'Send before as an ISO time.' }, 400);
    before = parsed.toISOString();
  }

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data, error } = await admin.rpc('member_attendance_history', {
    p_email: email,
    p_library: libraryId,
    p_from: from,
    p_to: to,
    p_limit: limit,
    p_before: before,
    p_mobile: mobile,
  });
  if (error) return json({ error: 'Could not load attendance.' }, 500);
  if (!data) return json({ error: 'MEMBER_NOT_FOUND' }, 404);
  return json(data);
});
