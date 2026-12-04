// admin_backup: a backup of the whole app (every table as JSON + all storage files), zipped.
// - Manual (Administration, signed in, "settings" permission): returns the zip to download and save anywhere.
// - Nightly (pg_cron job "edox-nightly-backup", header x-backup-token): uploads the zip to the connected Google Drive.
// Every run is listed in the backups table (date, size, status).
//
// Secrets for Google Drive: GOOGLE_DRIVE_CLIENT_ID, GOOGLE_DRIVE_CLIENT_SECRET (see drive_oauth).
import { createClient, SupabaseClient } from 'jsr:@supabase/supabase-js@2';
import { strToU8, zipSync } from 'npm:fflate@0.8.2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Expose-Headers': 'content-disposition, x-backup-size',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } });

const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? Deno.env.get('SUPABASE_PUBLISHABLE_KEY')!;
const admin = createClient(supabaseUrl, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

const stamp = () => new Date().toISOString().replace(/[:.]/g, '-').slice(0, 19);

/** Every table (as JSON) and every storage file, in one zip. */
async function buildBackup(db: SupabaseClient) {
  const files: Record<string, Uint8Array> = {};
  const { data: tables, error } = await db.rpc('backup_table_list');
  if (error) throw new Error(`table list: ${error.message}`);
  const counts: Record<string, number> = {};
  let rows = 0;
  for (const table of (tables ?? []) as string[]) {
    const all: unknown[] = [];
    for (let from = 0; ; from += 1000) {
      const { data, error: e } = await db.from(table).select('*').range(from, from + 999);
      if (e) throw new Error(`${table}: ${e.message}`);
      all.push(...(data ?? []));
      if (!data || data.length < 1000) break;
    }
    files[`tables/${table}.json`] = strToU8(JSON.stringify(all));
    counts[table] = all.length;
    rows += all.length;
  }

  let fileCount = 0;
  const { data: buckets } = await db.storage.listBuckets();
  for (const bucket of buckets ?? []) {
    const walk = async (prefix: string): Promise<void> => {
      for (let offset = 0; ; offset += 1000) {
        const { data: items } = await db.storage.from(bucket.name).list(prefix, { limit: 1000, offset });
        for (const item of items ?? []) {
          const path = prefix ? `${prefix}/${item.name}` : item.name;
          if (item.id == null) {
            await walk(path); // a folder
          } else {
            const { data: blob } = await db.storage.from(bucket.name).download(path);
            if (blob) {
              files[`storage/${bucket.name}/${path}`] = new Uint8Array(await blob.arrayBuffer());
              fileCount++;
            }
          }
        }
        if (!items || items.length < 1000) break;
      }
    };
    await walk('');
  }

  files['manifest.json'] = strToU8(JSON.stringify({
    app: 'EDOX Library',
    created_at: new Date().toISOString(),
    tables: counts,
    rows,
    storage_files: fileCount,
    restore: 'Each tables/<name>.json holds the rows of that table. Import them in order of foreign keys.',
  }, null, 2));
  const zip = zipSync(files, { level: 6 });
  return { zip, tables: Object.keys(counts).length, rows, files: fileCount };
}

async function driveAccessToken(): Promise<string> {
  const { data: secret } = await admin.from('edox_secrets').select('value').eq('key', 'google_drive_refresh_token')
    .maybeSingle();
  if (!secret) throw new Error('Google Drive is not connected');
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      client_id: Deno.env.get('GOOGLE_DRIVE_CLIENT_ID') ?? '',
      client_secret: Deno.env.get('GOOGLE_DRIVE_CLIENT_SECRET') ?? '',
      refresh_token: secret.value,
      grant_type: 'refresh_token',
    }),
  });
  const body = await res.json();
  if (!res.ok || !body.access_token) throw new Error(`Google token: ${body.error_description ?? body.error ?? res.status}`);
  return body.access_token;
}

async function driveFolder(token: string): Promise<string> {
  const { data: s } = await admin.from('backup_settings').select('drive_folder_id').maybeSingle();
  if (s?.drive_folder_id) return s.drive_folder_id;
  const res = await fetch('https://www.googleapis.com/drive/v3/files', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: 'EDOX Library backups', mimeType: 'application/vnd.google-apps.folder' }),
  });
  const folder = await res.json();
  if (!res.ok) throw new Error(`Drive folder: ${folder.error?.message ?? res.status}`);
  await admin.from('backup_settings').update({ drive_folder_id: folder.id }).eq('id', true);
  return folder.id;
}

async function uploadToDrive(zip: Uint8Array, name: string): Promise<string> {
  const token = await driveAccessToken();
  const folder = await driveFolder(token);
  const boundary = `edox${crypto.randomUUID()}`;
  const head = strToU8(
    `--${boundary}\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n` +
      JSON.stringify({ name, parents: [folder] }) +
      `\r\n--${boundary}\r\nContent-Type: application/zip\r\n\r\n`,
  );
  const tail = strToU8(`\r\n--${boundary}--`);
  const body = new Uint8Array(head.length + zip.length + tail.length);
  body.set(head, 0);
  body.set(zip, head.length);
  body.set(tail, head.length + zip.length);
  const res = await fetch('https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': `multipart/related; boundary=${boundary}` },
    body,
  });
  const file = await res.json();
  if (!res.ok) throw new Error(`Drive upload: ${file.error?.message ?? res.status}`);
  return file.id;
}

async function nightly(backupId: string) {
  try {
    const result = await buildBackup(admin);
    const driveId = await uploadToDrive(result.zip, `edox-backup-${stamp()}.zip`);
    await admin.from('backups').update({
      status: 'done', size_bytes: result.zip.length, tables: result.tables, rows: result.rows, files: result.files,
      drive_file_id: driveId, finished_at: new Date().toISOString(),
    }).eq('id', backupId);
  } catch (e) {
    console.error('nightly backup', e);
    await admin.from('backups').update({ status: 'failed', error: String((e as Error).message ?? e).slice(0, 500),
      finished_at: new Date().toISOString() }).eq('id', backupId);
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

  // Nightly job from pg_cron.
  const cronToken = req.headers.get('x-backup-token');
  if (cronToken) {
    const { data: s } = await admin.from('backup_settings').select('cron_token, drive_connected_at').maybeSingle();
    if (!s || s.cron_token !== cronToken) return json({ error: 'Not allowed.' }, 401);
    if (!s.drive_connected_at) {
      await admin.from('backups').insert({ kind: 'nightly', status: 'skipped', error: 'Google Drive is not connected',
        finished_at: new Date().toISOString() });
      return json({ skipped: true });
    }
    const { data: row } = await admin.from('backups').insert({ kind: 'nightly' }).select('id').single();
    // @ts-ignore EdgeRuntime is provided by Supabase
    EdgeRuntime.waitUntil(nightly(row!.id));
    return json({ started: true }, 202);
  }

  // Manual backup by an admin with the "settings" permission.
  const user = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
  });
  const { data: allowed } = await user.rpc('has_admin_permission', { perm: 'settings' });
  if (allowed !== true) return json({ error: 'Only Administration (Settings permission) can back up the app.' }, 403);
  const { data: me } = await user.auth.getUser();
  const { data: row } = await admin.from('backups').insert({ kind: 'manual', created_by: me?.user?.id ?? null })
    .select('id').single();
  try {
    const result = await buildBackup(admin);
    await admin.from('backups').update({
      status: 'done', size_bytes: result.zip.length, tables: result.tables, rows: result.rows, files: result.files,
      finished_at: new Date().toISOString(),
    }).eq('id', row!.id);
    return new Response(result.zip, {
      headers: {
        ...corsHeaders,
        // octet-stream: the app's Supabase client hands binary bodies back as bytes only with this type.
        'Content-Type': 'application/octet-stream',
        'Content-Disposition': `attachment; filename="edox-backup-${stamp()}.zip"`,
        'x-backup-size': String(result.zip.length),
      },
    });
  } catch (e) {
    await admin.from('backups').update({ status: 'failed', error: String((e as Error).message ?? e).slice(0, 500),
      finished_at: new Date().toISOString() }).eq('id', row!.id);
    return json({ error: 'The backup failed. Please try again.' }, 500);
  }
});
