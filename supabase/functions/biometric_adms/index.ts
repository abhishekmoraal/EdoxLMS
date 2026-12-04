// biometric_adms: the server side of the eSSL / ZKTeco ADMS ("cloud server", push) protocol.
//
// The machine is set to a server address and port (Menu > Comm > Cloud Server Setting) and calls:
//   GET  /iclock/cdata?SN=..&options=all   hello: we answer the upload settings (stamps, delay ...)
//   POST /iclock/cdata?SN=..&table=ATTLOG   punches: "PIN<TAB>2026-11-28 09:00:00<TAB>status<TAB>verify..."
//   POST /iclock/cdata?SN=..&table=OPERLOG  users and fingerprints: "USER PIN=5<TAB>Name=..", "FP PIN=5<TAB>FID=6.."
//   GET  /iclock/getrequest?SN=..           work for the machine: "C:<id>:DATA UPDATE USERINFO PIN=5<TAB>..."
//   POST /iclock/devicecmd?SN=..            results: "ID=<id>&Return=0&CMD=DATA"
// Machines only use those fixed paths, usually over plain HTTP, so a small relay forwards them here (see
// tools/adms-relay and docs/SETUP.md section 12). Everything else happens in the database functions
// biometric_adms_* (unknown serial numbers get nothing).
//
// Optional secret EDOX_ADMS_RELAY_KEY: when set, only requests carrying the same x-edox-relay-key header (added by
// the relay) are served, so nobody can call this function directly.
import { createClient } from 'jsr:@supabase/supabase-js@2';

const text = (body: string, status = 200) =>
  new Response(body, { status, headers: { 'Content-Type': 'text/plain' } });

const safeEqual = (a: string, b: string) => {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
};

/** "PIN=5\tFID=6\tTMP=..." -> { pin: '5', fid: '6', ... } (keys in lower case). */
export function fields(data: string): Record<string, string> {
  const out: Record<string, string> = {};
  for (const part of data.split('\t')) {
    const eq = part.indexOf('=');
    if (eq > 0) out[part.slice(0, eq).trim().toLowerCase()] = part.slice(eq + 1);
  }
  return out;
}

type Punch = { pin: string; time: string };
type Record_ = { kind: string; pin: string; slot: string; data: string };

/** ATTLOG lines: PIN, time, then status / verify / work code we do not need. */
export function parsePunches(body: string): Punch[] {
  const out: Punch[] = [];
  for (const raw of body.split('\n')) {
    const cols = raw.replace(/\r$/, '').split('\t');
    const pin = (cols[0] ?? '').trim();
    const time = (cols[1] ?? '').trim();
    if (/^[0-9]{1,9}$/.test(pin) && /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}(:\d{2})?$/.test(time)) {
      out.push({ pin: String(Number(pin)), time: time.length === 16 ? `${time}:00` : time });
    }
  }
  return out;
}

const PREFIX: Record<string, string> = { USER: 'USERINFO', FP: 'FINGERTMP', FACE: 'FACE', BIODATA: 'BIODATA' };
const TABLE_KIND: Record<string, string> = {
  USERINFO: 'USERINFO',
  USER: 'USERINFO',
  FINGERTMP: 'FINGERTMP',
  FACE: 'FACE',
  BIODATA: 'BIODATA',
};

/** OPERLOG / USERINFO / FINGERTMP / FACE / BIODATA lines -> what to keep (user records and templates). */
export function parseRecords(body: string, table: string): { records: Record_[]; lines: number } {
  const records: Record_[] = [];
  let lines = 0;
  for (const raw of body.split('\n')) {
    const line = raw.replace(/\r$/, '');
    if (!line.trim()) continue;
    lines++;
    let kind = '';
    let data = line;
    const space = line.indexOf(' ');
    const head = space > 0 ? line.slice(0, space) : '';
    if (head && PREFIX[head]) {
      kind = PREFIX[head];
      data = line.slice(space + 1);
    } else if (head && /^[A-Z]+$/.test(head)) {
      continue; // OPLOG, USERPIC, BIOPHOTO ...: not needed
    } else {
      kind = TABLE_KIND[table] ?? '';
    }
    if (!kind) continue;
    const f = fields(data);
    const pinRaw = f.pin ?? '';
    if (!/^[0-9]{1,9}$/.test(pinRaw)) continue;
    const pin = String(Number(pinRaw));
    const slot = kind === 'USERINFO'
      ? '0'
      : kind === 'BIODATA'
      ? `${f.type ?? '0'}-${f.no ?? '0'}-${f.index ?? '0'}`
      : (f.fid ?? '0');
    records.push({ kind, pin, slot, data });
  }
  return { records, lines };
}

/** The upload settings sent at hello. Delay 60: the machine asks for work every minute; punches go up at once. */
export function options(sn: string, attStamp: string | null, opStamp: string | null): string {
  return [
    `GET OPTION FROM: ${sn}`,
    `ATTLOGStamp=${attStamp ?? 'None'}`,
    `OPERLOGStamp=${opStamp ?? 'None'}`,
    'ATTPHOTOStamp=None',
    'ErrorDelay=60',
    'Delay=60',
    'TransTimes=00:00;14:05',
    'TransInterval=1',
    'TransFlag=TransData AttLog OpLog EnrollUser ChgUser EnrollFP ChgFP FACE',
    'Realtime=1',
    'Encrypt=None',
  ].join('\n');
}

/** "ID=12&Return=0&CMD=DATA" lines -> [{id, return}]. */
export function parseResults(body: string): { id: number; return: number }[] {
  const out: { id: number; return: number }[] = [];
  for (const raw of body.split('\n')) {
    const p = new URLSearchParams(raw.trim());
    const id = Number(p.get('ID'));
    if (Number.isInteger(id) && id > 0) out.push({ id, return: Number(p.get('Return') ?? '0') || 0 });
  }
  return out;
}

Deno.serve(async (req) => {
  const relayKey = Deno.env.get('EDOX_ADMS_RELAY_KEY');
  if (relayKey && !safeEqual(req.headers.get('x-edox-relay-key') ?? '', relayKey)) return text('Not allowed', 401);

  const url = new URL(req.url);
  const path = url.pathname.replace(/\/+$/, '');
  const sn = (url.searchParams.get('SN') ?? '').trim();
  if (!sn || sn.length > 40) return text('OK');

  const supabase = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });

  try {
    // Hello: upload settings, or plain OK for a machine no library has linked.
    if (path.endsWith('/iclock/cdata') && req.method === 'GET') {
      const firmware = url.searchParams.get('pushver') ?? url.searchParams.get('Ver') ?? '';
      const { data, error } = await supabase.rpc('biometric_adms_hello', { p_sn: sn, p_firmware: firmware });
      if (error) throw error;
      if (!data) return text('OK');
      return text(options(sn, data.att_stamp ?? null, data.op_stamp ?? null));
    }

    // Uploads: punches, users and fingerprints (photos are not kept).
    if (path.endsWith('/iclock/cdata') && req.method === 'POST') {
      const table = (url.searchParams.get('table') ?? '').toUpperCase();
      const stamp = url.searchParams.get('Stamp') ?? url.searchParams.get('OpStamp') ?? '';
      if (table === 'ATTPHOTO' || table === 'BIOPHOTO' || table === 'USERPIC') return text('OK');
      const body = await req.text();
      const punches = table === 'ATTLOG' ? parsePunches(body) : [];
      const { records, lines } = table === 'ATTLOG' ? { records: [], lines: 0 } : parseRecords(body, table);
      const { error } = await supabase.rpc('biometric_adms_upload', {
        p_sn: sn,
        p_table: table,
        p_stamp: stamp,
        p_punches: punches,
        p_records: records,
      });
      if (error) throw error;
      const count = table === 'ATTLOG' ? body.split('\n').filter((l) => l.trim()).length : lines;
      return text(`OK: ${count}`);
    }

    // Work for the machine.
    if (path.endsWith('/iclock/getrequest')) {
      const { data, error } = await supabase.rpc('biometric_adms_commands', { p_sn: sn });
      if (error) throw error;
      const rows = (data ?? []) as { id: number; command: string }[];
      if (!rows.length) return text('OK');
      return text(rows.map((r) => `C:${r.id}:${r.command}`).join('\n') + '\n');
    }

    // Results of the commands.
    if (path.endsWith('/iclock/devicecmd')) {
      const results = parseResults(await req.text());
      if (results.length) {
        const { error } = await supabase.rpc('biometric_adms_results', { p_sn: sn, p_results: results });
        if (error) throw error;
      }
      return text('OK');
    }

    return text('OK');
  } catch (e) {
    console.error(`ADMS ${path} from ${sn}: ${e instanceof Error ? e.message : JSON.stringify(e)}`);
    // The machine retries after ErrorDelay.
    return text('ERROR', 500);
  }
});
