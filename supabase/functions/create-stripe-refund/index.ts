import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { stripePost } from '../_shared/stripe.ts';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status,
  headers: { ...cors, 'Content-Type': 'application/json' },
});

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Método não permitido.' }, 405);

  const url = Deno.env.get('SUPABASE_URL')!;
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
  const admin = createClient(url, serviceKey);
  let paymentId: string | null = null;

  try {
    const userClient = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
      global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    });
    const { data: { user }, error: authError } = await userClient.auth.getUser();
    if (authError || !user) return json({ error: 'Sessão inválida. Entre novamente.' }, 401);

    const body = await req.json();
    paymentId = String(body.payment_id ?? '').trim();
    const reason = String(body.reason ?? '').trim().slice(0, 500);
    const action = String(body.action ?? 'approve_request');
    if (!/^[0-9a-f-]{36}$/i.test(paymentId)) return json({ error: 'Pagamento inválido.' }, 400);

    const { data: payment, error: paymentError } = await admin.from('payments')
      .select('id,customer_id,company_id,provider,provider_order_id,status,paid_at,amount_cents,refund_status,refund_request_status,refund_request_reason')
      .eq('id', paymentId).maybeSingle();
    if (paymentError || !payment) return json({ error: 'Pagamento não encontrado.' }, 404);

    if (action === 'request') {
      if (payment.customer_id !== user.id) return json({ error: 'Este pagamento não pertence à sua conta.' }, 403);
      if (payment.status !== 'paid' || payment.provider !== 'stripe' || !payment.provider_order_id) return json({ error: 'Somente pagamentos confirmados pela Stripe podem receber solicitação de reembolso.' }, 409);
      if (!payment.paid_at) return json({ error: 'Não foi possível confirmar a data do pagamento. Entre em contato com o suporte.' }, 409);
      const paidAtMs = new Date(payment.paid_at).getTime();
      if (!Number.isFinite(paidAtMs)) return json({ error: 'A data de confirmação do pagamento é inválida. Entre em contato com o suporte.' }, 409);
      const refundDeadlineMs = paidAtMs + 7 * 24 * 60 * 60 * 1000;
      if (Date.now() > refundDeadlineMs) return json({ error: 'O prazo para solicitar reembolso é de até 7 dias corridos após a confirmação do pagamento e já terminou.' }, 409);
      if (payment.refund_status === 'processing' || payment.refund_status === 'pending' || payment.refund_status === 'succeeded') return json({ error: 'Este pagamento já possui um reembolso em andamento ou concluído.' }, 409);
      const { data: requested, error: requestError } = await admin.from('payments').update({
        refund_request_status: 'requested', refund_request_reason: reason, refund_requested_at: new Date().toISOString(), refund_decision_reason: null,
      }).eq('id', paymentId).eq('customer_id', user.id).eq('status', 'paid')
        .in('refund_request_status', ['none', 'rejected']).select('id').maybeSingle();
      if (requestError) throw requestError;
      if (!requested) return json({ error: 'Não foi possível registrar a solicitação. Verifique se já existe uma solicitação ativa.' }, 409);
      const { data: company } = await admin.from('companies').select('id,owner_id,name').eq('id', payment.company_id).maybeSingle();
      if (company?.owner_id) {
        const { error: notificationError } = await admin.from('user_notifications').insert({
          user_id: company.owner_id, company_id: company.id, title: 'Nova solicitação de reembolso',
          message: `Um cliente solicitou reembolso de R$ ${(payment.amount_cents / 100).toFixed(2).replace('.', ',')} em ${company.name}. Motivo: ${reason || 'Não informado'}`,
          notification_type: 'refund_request',
        });
        if (notificationError) throw notificationError;
      }
      return json({ success: true, request_status: 'requested' });
    }

    const { data: company } = await admin.from('companies').select('id,owner_id').eq('owner_id', user.id).eq('id', payment.company_id).maybeSingle();
    if (!company) return json({ error: 'Pagamento não pertence à sua empresa.' }, 403);
    if (action !== 'approve_request' || payment.refund_request_status !== 'requested') return json({ error: 'Não existe uma solicitação pendente para aprovar.' }, 409);
    if (payment.provider !== 'stripe' || !payment.provider_order_id) return json({ error: 'Este pagamento não pode ser reembolsado pela Stripe.' }, 400);
    if (payment.status !== 'paid') return json({ error: 'Somente pagamentos confirmados podem ser reembolsados.' }, 409);

    const secret = (Deno.env.get('STRIPE_SECRET_KEY') ?? '').trim();
    if (!/^(sk|rk)_(test|live)_/.test(secret)) return json({ error: 'Configure STRIPE_SECRET_KEY no Supabase Secrets.' }, 503);

    // Claim atômico: impede dois reembolsos simultâneos para o mesmo pagamento.
    const { data: claimed, error: claimError } = await admin.from('payments')
      .update({ refund_status: 'processing', refund_reason: reason || 'Solicitado pela empresa', updated_at: new Date().toISOString() })
      .eq('id', paymentId).eq('company_id', company.id).eq('status', 'paid')
      .eq('refund_request_status', 'requested').in('refund_status', ['none', 'failed'])
      .select('id').maybeSingle();
    if (claimError) throw claimError;
    if (!claimed) return json({ error: 'Este pagamento já possui um reembolso iniciado ou não está mais disponível.' }, 409);

    const params = new URLSearchParams();
    params.set('payment_intent', String(payment.provider_order_id));
    params.set('reverse_transfer', 'true');
    params.set('refund_application_fee', 'true');
    params.set('metadata[plim_payment_id]', paymentId);
    params.set('metadata[plim_company_id]', String(company.id));
    params.set('metadata[refund_reason]', reason || 'Solicitado pela empresa');

    const refund = await stripePost('/v1/refunds', secret, params, `plim-full-refund-${paymentId}`);
    const refundStatus = refund.status === 'succeeded' ? 'succeeded' : 'pending';
    const update = await admin.from('payments').update({
      refund_request_status: 'approved', refund_decision_reason: reason || null, refund_decided_at: new Date().toISOString(),
      refund_status: refundStatus,
      stripe_refund_id: refund.id,
      refunded_amount_cents: refundStatus === 'succeeded' ? Number(refund.amount ?? payment.amount_cents) : 0,
      updated_at: new Date().toISOString(),
    }).eq('id', paymentId);
    if (update.error) throw update.error;

    await admin.from('user_notifications').insert({ user_id: payment.customer_id, company_id: company.id, title: 'Reembolso aprovado', message: refundStatus === 'succeeded' ? 'A empresa aprovou seu reembolso e a Stripe confirmou a devolução.' : 'A empresa aprovou seu reembolso. A Stripe ainda está processando a devolução.', notification_type: 'refund_approved' });
    return json({ success: true, refund: { id: refund.id, status: refundStatus, amount_cents: Number(refund.amount ?? payment.amount_cents) } });
  } catch (error) {
    if (paymentId) {
      await admin.from('payments').update({ refund_status: 'failed', updated_at: new Date().toISOString() })
        .eq('id', paymentId).eq('refund_status', 'processing');
    }
    return json({ error: error instanceof Error ? error.message : 'Não foi possível solicitar o reembolso.' }, 500);
  }
});
