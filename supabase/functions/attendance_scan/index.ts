// attendance_scan: a student scans the library's attendance QR in the EDOX student app (a separate project). The
// EDOX app's server calls this function with the shared API key and the student's verified email or mobile number.
//
// Body: { qr_code, email | mobile, latitude, longitude, accuracy_m, is_mocked, device_id, device_info, timestamp,
//         nonce }   (mobile wins when both are sent; the answer also has the member's `mobile`)
// Checks here: API key, request time (+/- 2 minutes), mock location, accuracy (worse than 100 m: retry), and the
// distance from the library's GPS point (Haversine, on the server). The database then checks the QR signature,
// replay (nonce), membership, "Plan expired", the member's registered phone and repeated scans, and toggles
// check-in / check-out for today.
//
// Secret: EDOX_APP_API_KEY (the same value is kept by the EDOX app's server; never in a mobile app).
import { createClient } from 'jsr:@supabase/supabase-js@2';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
const refuse = (code: string, message: string, status = 400) => json({ ok: false, code, error: message }, status);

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

/** Metres between two points (Haversine). */
export function distanceMetres(lat1: number, lon1: number, lat2: number, lon2: number): number {
  const r = 6371000;
  const rad = (d: number) => (d * Math.PI) / 180;
  const dLat = rad(lat2 - lat1);
  const dLon = rad(lon2 - lon1);
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(dLon / 2) ** 2;
  return 2 * r * Math.asin(Math.sqrt(a));
}

const MAX_ACCURACY_M = 100;
const MAX_AGE_MS = 2 * 60 * 1000;

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  const apiKey = Deno.env.get('EDOX_APP_API_KEY');
  if (!apiKey) return refuse('NOT_SET_UP', 'Attendance is not set up yet.', 503);
  if (!safeEqual(req.headers.get('x-edox-api-key') ?? '', apiKey)) return refuse('UNAUTHORIZED', 'Not allowed.', 401);

  let b: Record<string, unknown>;
  try {
    b = await req.json();
  } catch (_) {
    return refuse('BAD_REQUEST', 'Invalid request.');
  }
  const code = String(b.qr_code ?? '');
  const email = String(b.email ?? '').trim().toLowerCase();
  const hasMobile = b.mobile != null && b.mobile !== '';
  const mobile = hasMobile ? normaliseMobile(b.mobile) : null;
  const lat = Number(b.latitude);
  const lng = Number(b.longitude);
  const accuracy = Number(b.accuracy_m);
  const deviceId = String(b.device_id ?? '').trim();
  const nonce = String(b.nonce ?? '');
  const timestamp = Number(b.timestamp);

  const member = hasMobile ? mobile !== null : email.includes('@');
  if (!code || !member || !deviceId || !Number.isFinite(lat) || !Number.isFinite(lng)) {
    return refuse('BAD_REQUEST', 'Invalid request.');
  }
  if (!Number.isFinite(timestamp) || Math.abs(Date.now() - timestamp) > MAX_AGE_MS) {
    return refuse('EXPIRED_REQUEST', 'This scan is too old. Please scan again.');
  }
  if (b.is_mocked === true) return refuse('MOCK_LOCATION', 'Fake location detected. Turn off mock location apps.');
  if (!Number.isFinite(accuracy) || accuracy > MAX_ACCURACY_M) {
    return refuse('LOW_ACCURACY', 'Your location is not accurate enough. Move to an open spot and try again.');
  }

  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: place } = await admin.rpc('attendance_location_for_code', { p_code: code });
  if (!place) return refuse('INVALID_QR', 'This QR is not valid. Scan the QR at the library gate.');
  if (place.latitude == null || place.longitude == null) {
    return refuse('NO_LIBRARY_LOCATION', 'The library has not set its location yet.');
  }
  const distance = distanceMetres(lat, lng, Number(place.latitude), Number(place.longitude));
  if (distance > Number(place.radius_m)) return refuse('OUT_OF_RANGE', 'You are not at the library.');

  const { data, error } = await admin.rpc('record_qr_attendance', {
    p_code: code,
    p_email: email,
    p_device_id: deviceId.slice(0, 200),
    p_device_info: typeof b.device_info === 'object' && b.device_info ? b.device_info : {},
    p_lat: lat,
    p_lng: lng,
    p_accuracy: accuracy,
    p_distance: Math.round(distance * 10) / 10,
    p_nonce: nonce,
    p_mobile: mobile,
  });
  if (error) {
    const match = /^([A-Z_]+): (.*)$/.exec(error.message);
    if (match) return refuse(match[1], match[2], match[1] === 'TOO_SOON' ? 429 : 400);
    console.error('record_qr_attendance', error.message);
    return refuse('ERROR', 'Could not mark attendance. Please try again.', 500);
  }
  return json({ ok: true, ...data });
});
