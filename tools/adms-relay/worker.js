// EDOX ADMS relay (Cloudflare Worker, free plan).
//
// eSSL / ZKTeco machines can only be given a server address and port, they always call fixed paths like
// /iclock/cdata, and many only speak plain HTTP. Supabase Edge Functions live under
// https://<project>.supabase.co/functions/v1/<name>/ and need HTTPS. This Worker sits on your own domain
// (e.g. adms.example.com, HTTP and HTTPS) and forwards every /iclock/... request to the biometric_adms function,
// adding the shared relay key. It keeps nothing.
//
// Settings (Worker > Settings > Variables):
//   EDOX_FUNCTION_URL    https://nfawukwnuirgnpdldmuk.supabase.co/functions/v1/biometric_adms
//   EDOX_ADMS_RELAY_KEY  the same long random value as the Supabase secret EDOX_ADMS_RELAY_KEY (mark it as secret)
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (!url.pathname.startsWith('/iclock/')) return new Response('OK', { headers: { 'Content-Type': 'text/plain' } });

    const target = `${env.EDOX_FUNCTION_URL.replace(/\/+$/, '')}${url.pathname}${url.search}`;
    const headers = new Headers();
    headers.set('Content-Type', request.headers.get('Content-Type') ?? 'text/plain');
    headers.set('x-edox-relay-key', env.EDOX_ADMS_RELAY_KEY ?? '');
    const hasBody = request.method !== 'GET' && request.method !== 'HEAD';
    const response = await fetch(target, {
      method: request.method,
      headers,
      body: hasBody ? await request.arrayBuffer() : undefined,
    });
    // Machines expect a short plain-text answer.
    return new Response(await response.text(), {
      status: response.status,
      headers: { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' },
    });
  },
};
