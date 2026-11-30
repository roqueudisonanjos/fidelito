import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

async function validSignature(body: string, signature: string, key: string) {
  const normalized = signature.startsWith('sha1=') ? signature.slice(5) : signature;
  const cryptoKey = await crypto.subtle.importKey('raw', new TextEncoder().encode(key), { name: 'HMAC', hash: 'SHA-1' }, false, ['sign']);
  const digest = new Uint8Array(await crypto.subtle.sign('HMAC', cryptoKey, new TextEncoder().encode(body)));
  const expected = [...digest].map((b) => b.toString(16).padStart(2, '0')).join('');
  return expected.length === normalized.length && [...expected].every((c, i) => c === normalized[i]);
}
Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('Method not allowed', { status: 405 });
  const raw = await req.text();
  const key = Deno.env.get('PAGARME_SECRET_KEY') ?? '';
  const signature = req.headers.get('X-Hub-Signature') ?? '';
  if (!key || !signature || !(await validSignature(raw, signature, key))) return new Response('Invalid signature', { status: 401 });
  try {
    const event = JSON.parse(raw);
    const type = String(event.type ?? event.event ?? '');
    const data = event.data ?? event;
    const orderId = data.id && String(data.id).startsWith('or_') ? data.id : (data.order?.id ?? data.order_id);
    const chargeId = data.id && String(data.id).startsWith('ch_') ? data.id : (data.charge?.id ?? null);
    if (!orderId) return new Response('Missing order id', { status: 400 });
    const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
    const { error } = await admin.rpc('process_pagarme_payment_event', {
      p_event_id: String(event.id ?? `${type}:${orderId}:${data.status ?? ''}`),
      p_event_type: type, p_provider_order_id: String(orderId), p_provider_charge_id: chargeId,
      p_payload: event,
    });
    if (error) throw error;
    return new Response('ok', { status: 200 });
  } catch (e) { return new Response(e instanceof Error ? e.message : 'Webhook error', { status: 500 }); }
});
