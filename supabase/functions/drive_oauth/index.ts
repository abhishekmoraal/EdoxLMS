// drive_oauth: connects Administration's Google Drive once, for the nightly backup.
// 1. POST (signed in, "settings" permission) returns Google's consent page URL.
// 2. Google sends the browser back here (GET ?code&state); the refresh token is stored in the database only.
//
// Google Cloud: an OAuth client (Web application) with the redirect URI
//   https://<project>.supabase.co/functions/v1/drive_oauth
// and the Google Drive API enabled. Secrets: GOOGLE_DRIVE_CLIENT_ID, GOOGLE_DRIVE_CLIENT_SECRET.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, GET, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });
const page = (title: string, text: string, status = 200) =>
  new Response(
    `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">` +
      `<title>${title}</title><body style="font-family:sans-serif;max-width:480px;margin:48px auto;padding:0 16px">` +
      `<h2>${title}</h2><p>${text}</p></body>`,
    { status, headers: { 'Content-Type': 'text/html; charset=utf-8' } },
  );

const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
const redirectUri = `${supabaseUrl}/functions/v1/drive_oauth`;
const clientId = Deno.env.get('GOOGLE_DRIVE_CLIENT_ID') ?? '';
const clientSecret = Deno.env.get('GOOGLE_DRIVE_CLIENT_SECRET') ?? '';
const admin = createClient(supabaseUrl, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });

  if (req.method === 'POST') {
    const user = createClient(supabaseUrl, Deno.env.get('SUPABASE_ANON_KEY') ?? Deno.env.get('SUPABASE_PUBLISHABLE_KEY')!,
      { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } } });
    const { data: allowed } = await user.rpc('has_admin_permission', { perm: 'settings' });
    if (allowed !== true) return json({ error: 'Only Administration (Settings permission) can connect Google Drive.' }, 403);
    if (!clientId || !clientSecret) {
      return json({ error: 'Google Drive is not set up yet: add GOOGLE_DRIVE_CLIENT_ID and GOOGLE_DRIVE_CLIENT_SECRET.' }, 503);
    }
    const state = crypto.randomUUID() + crypto.randomUUID();
    await admin.from('backup_settings').update({
      oauth_state: state,
      oauth_state_expires_at: new Date(Date.now() + 10 * 60 * 1000).toISOString(),
    }).eq('id', true);
    const url = 'https://accounts.google.com/o/oauth2/v2/auth?' + new URLSearchParams({
      client_id: clientId,
      redirect_uri: redirectUri,
      response_type: 'code',
      scope: 'https://www.googleapis.com/auth/drive.file openid email',
      access_type: 'offline',
      prompt: 'consent',
      state,
    });
    return json({ url });
  }

  if (req.method !== 'GET') return json({ error: 'Method not allowed' }, 405);
  const params = new URL(req.url).searchParams;
  const code = params.get('code');
  const state = params.get('state');
  if (params.get('error')) return page('Not connected', 'Google Drive access was not given. You can close this tab.');
  const { data: s } = await admin.from('backup_settings').select('oauth_state, oauth_state_expires_at').maybeSingle();
  if (!code || !state || !s?.oauth_state || s.oauth_state !== state ||
      new Date(s.oauth_state_expires_at) < new Date()) {
    return page('Link expired', 'Please tap "Connect Google Drive" in Administration again.', 400);
  }

  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      code, client_id: clientId, client_secret: clientSecret, redirect_uri: redirectUri,
      grant_type: 'authorization_code',
    }),
  });
  const token = await res.json();
  if (!res.ok || !token.refresh_token) {
    console.error('drive token', JSON.stringify(token));
    return page('Not connected', 'Google did not give offline access. Please try again.', 400);
  }
  let email: string | null = null;
  try {
    email = JSON.parse(atob(String(token.id_token).split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).email ?? null;
  } catch (_) { /* the email is only shown in Administration */ }

  await admin.from('edox_secrets').upsert({ key: 'google_drive_refresh_token', value: token.refresh_token });
  await admin.from('backup_settings').update({
    drive_email: email, drive_folder_id: null, drive_connected_at: new Date().toISOString(),
    oauth_state: null, oauth_state_expires_at: null,
  }).eq('id', true);
  await admin.from('admin_activity_log').insert({ action: 'drive_connected', admin_name: 'Administration',
    details: { email } });
  return page('Google Drive connected', `Nightly backups will be saved to ${email ?? 'your Google Drive'} in the folder ` +
    '"EDOX Library backups". You can close this tab.');
});
