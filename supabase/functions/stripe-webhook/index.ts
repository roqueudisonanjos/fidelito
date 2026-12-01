import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

async function verifyStripeSignature(rawBody: string, signatureHeader: string, secret: string): Promise<boolean> {
  const parts = signatureHeader.split(',').map((part) => part.trim());
  const timestamp = parts.find((part) => part.startsWith('t='))?.slice(2);
  const signatures = parts.filter((part) => part.startsWith('v1=')).map((part) => part.slice(3));
  if (!timestamp || signatures.length === 0 || !/^\d+$/.test(timestamp)) return false;
  if (Math.abs(Date.now() / 1000 - Number(timestamp)) > 300) return false;
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const digest = new Uint8Array(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`${timestamp}.${rawBody}`)));
  const expected = [...digest].map((byte) => byte.toString(16).padStart(2, '0')).join('');
  return signatures.some((candidate) => {
    if (candidate.length !== expected.length) return false;
    let diff = 0;
    for (let i = 0; i < expected.length; i++) diff |= expected.charCodeAt(i) ^ candidate.charCodeAt(i);
    return diff === 0;
  });
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('Method not allowed', { status: 405 });
  const rawBody = await req.text();
  const webhookSecret = Deno.env.get('STRIPE_WEBHOOK_SECRET') ?? '';
  const signature = req.headers.get('Stripe-Signature') ?? '';
  if (!webhookSecret || !(await verifyStripeSignature(rawBody, signature, webhookSecret))) return new Response('Invalid Stripe signature', { status: 401 });

  try {
    const event = JSON.parse(rawBody);
    const object = event.data?.object ?? {};
    const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

    if (event.type === 'account.updated' && object.id) {
      const transfersEnabled = object.capabilities?.transfers === 'active';
      const detailsSubmitted = object.details_submitted === true;
      await admin.from('company_payment_accounts').update({
        stripe_account_status: detailsSubmitted && transfersEnabled ? 'active' : 'onboarding',
        details_submitted: detailsSubmitted,
        charges_enabled: object.charges_enabled === true,
        payouts_enabled: object.payouts_enabled === true,
        transfers_enabled: transfersEnabled,
        requirements_due: object.requirements?.currently_due ?? [],
        updated_at: new Date().toISOString(),
      }).eq('stripe_account_id', object.id);
      return new Response('ok', { status: 200 });
    }

    const supported = new Set([
      'payment_intent.succeeded', 'payment_intent.payment_failed', 'payment_intent.canceled',
      'charge.refunded', 'refund.updated', 'charge.dispute.created', 'charge.dispute.closed',
    ]);
    if (!supported.has(event.type)) return new Response('ignored', { status: 200 });

    const paymentIntentId = event.type.startsWith('payment_intent.')
      ? object.id
      : (typeof object.payment_intent === 'string' ? object.payment_intent : object.payment_intent?.id);
    if (!paymentIntentId) return new Response('Missing PaymentIntent ID', { status: 400 });

    const { error } = await admin.rpc('process_stripe_payment_event', {
      p_event_id: String(event.id),
      p_event_type: String(event.type),
      p_provider_order_id: String(paymentIntentId),
      p_provider_charge_id: typeof object.latest_charge === 'string' ? object.latest_charge : (typeof object.id === 'string' && object.id.startsWith('ch_') ? object.id : null),
      p_payload: event,
    });
    if (error) throw error;

    // Mantém o status e o valor efetivamente devolvido sincronizados com a Stripe.
    // O RPC acima também estorna os pontos quando o reembolso é integral.
    if (event.type === 'charge.refunded') {
      const amountRefunded = Number(object.amount_refunded ?? 0);
      const chargeAmount = Number(object.amount ?? 0);
      const fullRefund = object.refunded === true || (chargeAmount > 0 && amountRefunded >= chargeAmount);
      await admin.from('payments').update({
        refund_status: fullRefund ? 'succeeded' : 'pending',
        refunded_amount_cents: amountRefunded,
        ...(fullRefund ? { status: 'refunded', refunded_at: new Date().toISOString() } : {}),
        updated_at: new Date().toISOString(),
      }).eq('provider_order_id', String(paymentIntentId));
    } else if (event.type === 'refund.updated') {
      const refundStatus = object.status === 'succeeded' ? 'succeeded'
        : (object.status === 'failed' || object.status === 'canceled' ? 'failed' : 'pending');
      await admin.from('payments').update({
        refund_status: refundStatus,
        ...(refundStatus === 'succeeded' ? { refunded_amount_cents: Number(object.amount ?? 0) } : {}),
        updated_at: new Date().toISOString(),
      }).eq('provider_order_id', String(paymentIntentId));
    }
    return new Response('ok', { status: 200 });
  } catch (error) {
    return new Response(error instanceof Error ? error.message : 'Webhook processing error', { status: 500 });
  }
});
