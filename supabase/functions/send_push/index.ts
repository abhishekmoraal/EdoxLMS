// send_push: sends one row of public.notifications as a push to every device of its user, with Firebase Cloud
// Messaging (HTTP v1 API, free on the Spark plan). Called only by the database trigger notifications_push
// (pg_net), with the header x-push-token = edox_secrets.push_hook_token.
//
// Body: { notification_id }
// Secret: FIREBASE_SERVICE_ACCOUNT = the whole JSON of a Firebase service account key (Project settings > Service
// accounts > Generate new private key). Without it the function answers "not set up" and nothing is sent; the
// in-app notification is saved either way.
// Optional: EDOX_WEB_URL (e.g. https://app.example.com) so a web push opens the right page when tapped.
//
// Tokens Firebase reports as no longer valid (app removed, permission turned off) are deleted.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

const safeEqual = (a: string, b: string) => {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
};

/** The screen a tap opens (same rule as XPushRoutes in the app). */
export function routeFor(kind: string): string {
  return kind === 'daily_summary' ? '/home' : '/notifications';
}

type ServiceAccount = { project_id: string; client_email: string; private_key: string };

const b64url = (data: ArrayBuffer | Uint8Array | string) => {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : new Uint8Array(data);
  let s = '';
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};

let cached: { token: string; expires: number } | null = null;

/** OAuth access token for FCM from the service account (signed JWT, RS256), cached until shortly before expiry. */
async function accessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.expires > now + 60) return cached.token;
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, [
    'sign',
  ]);
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${header}.${claims}`));
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${header}.${claims}.${b64url(signature)}`,
    }),
  });
  const body = await res.json();
  if (!res.ok || !body.access_token) throw new Error(`Google token: ${res.status} ${JSON.stringify(body)}`);
  cached = { token: body.access_token, expires: now + Number(body.expires_in ?? 3600) };
  return cached.token;
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  const supabase = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });

  // Only the database trigger may call this.
  const { data: secret } = await supabase.from('edox_secrets').select('value').eq('key', 'push_hook_token').single();
  if (!secret?.value || !safeEqual(req.headers.get('x-push-token') ?? '', secret.value)) {
    return json({ error: 'Not allowed' }, 401);
  }

  let id = '';
  try {
    id = String((await req.json()).notification_id ?? '');
  } catch (_) {
    return json({ error: 'Invalid request' }, 400);
  }

  const raw = Deno.env.get('FIREBASE_SERVICE_ACCOUNT');
  if (!raw) return json({ ok: false, skipped: 'FIREBASE_SERVICE_ACCOUNT is not set up' });
  let sa: ServiceAccount;
  try {
    sa = JSON.parse(raw);
  } catch (_) {
    return json({ ok: false, error: 'FIREBASE_SERVICE_ACCOUNT is not valid JSON' }, 500);
  }

  const { data: n } = await supabase.from('notifications').select('id, user_id, library_id, kind, title, body')
    .eq('id', id).maybeSingle();
  if (!n) return json({ ok: false, error: 'Notification not found' }, 404);
  const { data: devices } = await supabase.from('device_tokens').select('id, token, platform').eq('user_id', n.user_id);
  if (!devices?.length) return json({ ok: true, sent: 0 });

  const route = routeFor(n.kind);
  const webUrl = (Deno.env.get('EDOX_WEB_URL') ?? '').replace(/\/+$/, '');
  const token = await accessToken(sa);
  let sent = 0;
  const stale: string[] = [];

  for (const d of devices) {
    const message: Record<string, unknown> = {
      token: d.token,
      notification: { title: n.title, body: n.body },
      data: { notification_id: n.id, kind: n.kind, library_id: n.library_id ?? '', route },
      android: { priority: 'HIGH', notification: { channel_id: 'edox_general', tag: n.id } },
      apns: { payload: { aps: { sound: 'default' } } },
    };
    if (webUrl) message.webpush = { fcm_options: { link: `${webUrl}/#${route}` } };
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ message }),
    });
    if (res.ok) {
      sent++;
      continue;
    }
    const error = await res.text();
    // Uninstalled app or a token Firebase no longer knows: stop sending to it.
    if (res.status === 404 || error.includes('UNREGISTERED') || error.includes('registration-token-not-registered')) {
      stale.push(d.id);
    } else {
      console.error(`FCM ${res.status} for ${d.platform}: ${error.slice(0, 300)}`);
    }
  }
  if (stale.length) await supabase.from('device_tokens').delete().in('id', stale);
  return json({ ok: true, sent, removed: stale.length });
});
