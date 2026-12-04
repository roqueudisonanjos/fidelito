import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { stripeV2Get, stripePost } from '../_shared/stripe.ts';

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

  const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
  const admin = createClient(supabaseUrl, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  let sessionToken: string | null = null;
  let localPaymentId: string | null = null;
  let claimed = false;

  try {
    const userClient = createClient(supabaseUrl, Deno.env.get('SUPABASE_ANON_KEY')!, {
      global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    });
    const { data: { user }, error: authError } = await userClient.auth.getUser();
    if (authError || !user) return json({ error: 'Sessão inválida. Entre novamente.' }, 401);

    const { data: profile } = await admin.from('profiles').select('full_name,role').eq('id', user.id).maybeSingle();
    if (profile?.role !== 'customer') return json({ error: 'Somente clientes podem pagar esta cobrança.' }, 403);

    const requestBody = await req.json();
    const paymentMethod = String(requestBody.payment_method ?? 'pix');
    const requestedEarnPoints = requestBody.earn_points === true;
    const saveCard = paymentMethod === 'card' && requestBody.save_card === true;
    if (!['pix', 'card'].includes(paymentMethod)) return json({ error: 'Forma de pagamento inválida.' }, 400);
    // Bloqueio temporário também no servidor: não basta ocultar a opção no aplicativo.
    if (paymentMethod === 'card') {
      return json({ error: 'O pagamento com cartão está temporariamente indisponível. Utilize Pix.' }, 403);
    }
    sessionToken = String(requestBody.token ?? '').trim();
    if (!/^[0-9a-f-]{36}$/i.test(sessionToken)) return json({ error: 'QR Code de pagamento inválido.' }, 400);

    const { data: claim, error: claimError } = await admin.rpc('claim_payment_qr_session', {
      p_token: sessionToken,
      p_customer_id: user.id,
    });
    if (claimError) throw claimError;
    if (!claim?.ok) return json({ error: claim?.reason ?? 'Cobrança indisponível ou já utilizada.' }, 409);
    claimed = true;

    const session = claim.session as Record<string, unknown>;
    const companyId = String(session.company_id);
    const amount = Number(session.amount_cents);
    const configuredPoints = Number(session.points_reward);
    const { data: membership, error: membershipError } = await admin.from('loyalty_accounts')
      .select('id').eq('company_id', companyId).eq('customer_id', user.id).is('left_at', null).maybeSingle();
    if (membershipError) throw membershipError;
    const loyaltyOptIn = !!membership || requestedEarnPoints;
    const points = loyaltyOptIn ? configuredPoints : 0;

    const [{ data: company }, { data: paymentAccount }] = await Promise.all([
      admin.from('companies').select('id,name,owner_id,active').eq('id', companyId).maybeSingle(),
      admin.from('company_payment_accounts').select('stripe_account_id,transfers_enabled').eq('company_id', companyId).maybeSingle(),
    ]);
    if (!company || !company.active) throw new Error('A empresa não está disponível para receber pagamentos.');
    if (!paymentAccount?.stripe_account_id) throw new Error('A empresa ainda não conectou sua conta Stripe.');

    const { data: customerAuth, error: customerAuthError } = await admin.auth.admin.getUserById(user.id);
    if (customerAuthError || !customerAuth?.user?.email || !profile?.full_name) {
      throw new Error('Seu cadastro precisa ter nome e e-mail válidos.');
    }
    const secret = (Deno.env.get('STRIPE_SECRET_KEY') ?? '').trim();
    if (!/^(sk|rk)_(test|live)_/.test(secret)) throw new Error('Configure STRIPE_SECRET_KEY no Supabase Secrets.');

    const connected = await stripeV2Get(
      `/v2/core/accounts/${paymentAccount.stripe_account_id}?include[0]=configuration.recipient&include[1]=requirements`,
      secret,
    );
    const transfersEnabled = connected.configuration?.recipient?.capabilities?.stripe_balance?.stripe_transfers?.status === 'active';
    if (!transfersEnabled) throw new Error('A conta Stripe da empresa ainda não está habilitada para receber repasses.');

    // Pix mantém 2%. Cartão: 7% + R$ 0,39 para absorver a tarifa fixa e o custo percentual do processador.
    const commissionPercent = paymentMethod === 'card' ? 7 : 2;
    const commissionFixedCents = paymentMethod === 'card' ? 39 : 0;
    const commission = Math.round(amount * commissionPercent / 100) + commissionFixedCents;
    if (commission <= 0 || commission >= amount) {
      throw new Error('O valor da cobrança é muito baixo para aplicar a comissão deste meio de pagamento.');
    }

    const { data: localPayment, error: insertError } = await admin.from('payments').insert({
      customer_id: user.id,
      company_id: companyId,
      offer_id: null,
      provider: 'stripe',
      source_type: 'in_store_loyalty',
      status: 'creating',
      payment_method: paymentMethod,
      amount_cents: amount,
      company_amount_cents: amount - commission,
      plim_commission_cents: commission,
      points_reward: points,
      loyalty_opt_in: loyaltyOptIn,
      offer_title_snapshot: 'Pagamento no estabelecimento',
      customer_name_snapshot: profile.full_name,
      metadata: {
        flow: 'single_company_payment_qr',
        payment_qr_session_id: session.id,
        split_model: 'destination_charge',
        commission_percent: commissionPercent,
        commission_fixed_cents: commissionFixedCents,
        company_name: company.name,
        loyalty_opt_in: loyaltyOptIn,
        save_card_requested: saveCard,
      },
    }).select('id').single();
    if (insertError || !localPayment) {
      throw new Error(`Não foi possível registrar o pagamento: ${insertError?.message ?? 'erro desconhecido'}`);
    }
    localPaymentId = String(localPayment.id);

    const { error: sessionUpdateError } = await admin.from('payment_qr_sessions')
      .update({ payment_id: localPaymentId, updated_at: new Date().toISOString() })
      .eq('token', sessionToken).eq('customer_id', user.id);
    if (sessionUpdateError) throw new Error(`Não foi possível vincular a cobrança ao pagamento: ${sessionUpdateError.message}`);

    let stripeCustomerId: string | null = null;
    let ephemeralKeySecret: string | null = null;
    if (paymentMethod === 'card') {
      const { data: customerProfile, error: customerProfileError } = await admin.from('stripe_customer_profiles')
        .select('stripe_customer_id').eq('customer_id', user.id).maybeSingle();
      if (customerProfileError) throw customerProfileError;
      stripeCustomerId = customerProfile?.stripe_customer_id ?? null;

      if (!stripeCustomerId && saveCard) {
        const customerParams = new URLSearchParams();
        customerParams.set('name', String(profile.full_name));
        customerParams.set('email', customerAuth.user.email);
        customerParams.set('metadata[plim_customer_id]', user.id);
        const stripeCustomer = await stripePost('/v1/customers', secret, customerParams, `plim-customer-${user.id}`);
        stripeCustomerId = String(stripeCustomer.id ?? '');
        if (!stripeCustomerId) throw new Error('A Stripe não retornou o cadastro seguro do cliente.');
        const { error: saveCustomerError } = await admin.from('stripe_customer_profiles').upsert({
          customer_id: user.id,
          stripe_customer_id: stripeCustomerId,
          updated_at: new Date().toISOString(),
        }, { onConflict: 'customer_id' });
        if (saveCustomerError) throw saveCustomerError;
      }

      if (stripeCustomerId) {
        const ephemeralParams = new URLSearchParams();
        ephemeralParams.set('customer', stripeCustomerId);
        const ephemeralKey = await stripePost('/v1/ephemeral_keys', secret, ephemeralParams);
        ephemeralKeySecret = String(ephemeralKey.secret ?? '');
        if (!ephemeralKeySecret) throw new Error('Não foi possível preparar o acesso seguro aos cartões salvos.');
      }
    }

    const params = new URLSearchParams();
    params.set('amount', String(amount));
    params.set('currency', 'brl');
    params.set('payment_method_types[0]', paymentMethod === 'pix' ? 'pix' : 'card');
    if (paymentMethod === 'pix') {
      params.set('payment_method_data[type]', 'pix');
      params.set('payment_method_data[billing_details][name]', String(profile.full_name));
      params.set('payment_method_data[billing_details][email]', customerAuth.user.email);
      params.set('payment_method_options[pix][expires_after_seconds]', '1800');
      params.set('confirm', 'true');
    } else if (stripeCustomerId) {
      params.set('customer', stripeCustomerId);
      if (saveCard) params.set('setup_future_usage', 'off_session');
    }
    params.set('application_fee_amount', String(commission));
    params.set('transfer_data[destination]', paymentAccount.stripe_account_id);
    params.set('description', `Plim - ${String(company.name).slice(0, 140)} - pagamento e fidelidade`);
    params.set('receipt_email', customerAuth.user.email);
    params.set('metadata[plim_payment_id]', localPaymentId);
    params.set('metadata[plim_company_id]', companyId);
    params.set('metadata[plim_customer_id]', user.id);
    params.set('metadata[plim_points_reward]', String(points));
    params.set('metadata[plim_flow]', 'single_company_payment_qr');
    params.set('metadata[plim_qr_session_id]', String(session.id));
    params.set('metadata[plim_payment_method]', paymentMethod);
    params.set('metadata[plim_commission_percent]', String(commissionPercent));
    params.set('metadata[plim_commission_fixed_cents]', String(commissionFixedCents));
    params.set('metadata[plim_save_card]', String(saveCard));

    const intent = await stripePost('/v1/payment_intents', secret, params, `plim-payment-qr-${String(session.id)}`);
    const qr = intent.next_action?.pix_display_qr_code ?? {};
    if (!intent.id) throw new Error('A Stripe não retornou o identificador do pagamento.');
    if (paymentMethod === 'pix' && !qr.data) {
      throw new Error('A Stripe não retornou o QR Code Pix. Confirme se o Pix está habilitado para a conta Plim.');
    }
    const expiresAt = qr.expires_at ? new Date(Number(qr.expires_at) * 1000).toISOString() : null;
    const { data: savedPayment, error: updateError } = await admin.from('payments').update({
      provider_order_id: intent.id,
      provider_charge_id: typeof intent.latest_charge === 'string' ? intent.latest_charge : null,
      status: 'pending',
      pix_qr_code: paymentMethod === 'pix' ? qr.data : null,
      pix_qr_code_url: paymentMethod === 'pix' ? (qr.image_url_png ?? qr.hosted_instructions_url ?? null) : null,
      pix_expires_at: expiresAt,
      metadata: {
        flow: 'single_company_payment_qr',
        payment_qr_session_id: session.id,
        split_model: 'destination_charge',
        stripe_payment_intent_status: intent.status,
        stripe_connected_account: paymentAccount.stripe_account_id,
        commission_percent: commissionPercent,
        commission_fixed_cents: commissionFixedCents,
        loyalty_opt_in: loyaltyOptIn,
        save_card_requested: saveCard,
      },
      updated_at: new Date().toISOString(),
    }).eq('id', localPaymentId)
      .select('id,status,pix_qr_code,pix_qr_code_url,pix_expires_at,amount_cents,points_reward,loyalty_opt_in,offer_title_snapshot').single();
    if (updateError || !savedPayment) {
      throw new Error(`Pagamento criado na Stripe, mas não foi possível salvar no Plim: ${updateError?.message ?? 'erro desconhecido'}`);
    }

    if (intent.status === 'succeeded') {
      await admin.rpc('process_stripe_payment_event', {
        p_event_id: `inline:${intent.id}:succeeded`,
        p_event_type: 'payment_intent.succeeded',
        p_provider_order_id: intent.id,
        p_provider_charge_id: typeof intent.latest_charge === 'string' ? intent.latest_charge : null,
        p_payload: intent,
      });
    }

    return json({ payment: {
      ...savedPayment,
      payment_intent_client_secret: paymentMethod === 'card' ? intent.client_secret : null,
      payment_method: paymentMethod,
      stripe_customer_id: stripeCustomerId,
      stripe_ephemeral_key: ephemeralKeySecret,
    } });
  } catch (error) {
    if (localPaymentId) {
      await admin.from('payments').update({ status: 'failed', updated_at: new Date().toISOString() })
        .eq('id', localPaymentId).eq('status', 'creating');
    }
    if (sessionToken && claimed) {
      await admin.rpc('finish_payment_qr_session', { p_token: sessionToken, p_status: 'failed', p_payment_id: localPaymentId });
    }
    return json({ error: error instanceof Error ? error.message : 'Não foi possível iniciar o pagamento.' }, 500);
  }
});
