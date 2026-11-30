import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { stripePost, stripeV2Post, stripeV2Get } from '../_shared/stripe.ts';

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Método não permitido.' }, 405);
  try {
    const authHeader = req.headers.get('Authorization') ?? '';
    const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
    const anonKey = Deno.env.get('SUPABASE_ANON_KEY')!;
    const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
    const userClient = createClient(supabaseUrl, anonKey, { global: { headers: { Authorization: authHeader } } });
    const { data: { user }, error: authError } = await userClient.auth.getUser();
    if (authError || !user) return json({ error: 'Sessão inválida. Entre novamente.' }, 401);

    const admin = createClient(supabaseUrl, serviceKey);
    const { data: company, error: companyError } = await admin.from('companies')
      .select('id,name,owner_id,active').eq('owner_id', user.id).maybeSingle();
    if (companyError || !company) return json({ error: 'Empresa não encontrada para este usuário.' }, 404);
    if (!company.active) return json({ error: 'A empresa está inativa.' }, 403);

    const secret = Deno.env.get('STRIPE_SECRET_KEY') ?? '';
    if (!secret.startsWith('sk_test_') && !secret.startsWith('rk_live')) {
      return json({ error: 'Configure STRIPE_SECRET_KEY no Supabase Secrets usando uma chave secreta da Stripe.' }, 503);
    }

    const { data: current } = await admin.from('company_payment_accounts')
      .select('id,stripe_account_id').eq('company_id', company.id).maybeSingle();
    let accountId = current?.stripe_account_id as string | null;

    if (!accountId) {
      const account = await stripeV2Post('/v2/core/accounts', secret, {
        contact_email: user.email,
        display_name: String(company.name).slice(0, 250),
        dashboard: 'express',
        identity: { country: 'br' },
        configuration: {
          // A validação atual da Stripe para esta conta exige card_payments
          // junto com stripe_transfers. As cobranças do Plim continuam sendo
          // criadas na conta da plataforma (Destination Charges).
          merchant: {
            capabilities: {
              card_payments: { requested: true },
            },
          },
          recipient: {
            capabilities: {
              stripe_balance: { stripe_transfers: { requested: true } },
            },
          },
        },
        defaults: {
          currency: 'brl',
          responsibilities: {
            fees_collector: 'application',
            losses_collector: 'application',
          },
          profile: { product_description: `Vendas de ofertas e programa de fidelidade da empresa ${String(company.name).slice(0, 150)}` },
        },
        metadata: { plim_company_id: company.id, plim_owner_id: user.id },
      }, `plim-connect-account-${company.id}`);
      accountId = account.id;
      const { error: saveError } = await admin.from('company_payment_accounts').upsert({
        company_id: company.id,
        provider: 'stripe',
        stripe_account_id: accountId,
        stripe_account_status: 'onboarding',
        recipient_status: 'onboarding',
        updated_at: new Date().toISOString(),
      }, { onConflict: 'company_id' });
      if (saveError) throw new Error(`Conta criada na Stripe, mas não foi possível salvar no Plim: ${saveError.message}`);
    }

    const returnUrl = Deno.env.get('STRIPE_CONNECT_RETURN_URL') ?? 'https://plim.web.app/#/company?stripe_connect=return';
    const refreshUrl = Deno.env.get('STRIPE_CONNECT_REFRESH_URL') ?? 'https://plim.web.app/#/company?stripe_connect=refresh';
    const linkParams = new URLSearchParams();
    linkParams.set('account', accountId);
    linkParams.set('type', 'account_onboarding');
    linkParams.set('return_url', returnUrl);
    linkParams.set('refresh_url', refreshUrl);
    const link = await stripePost('/v1/account_links', secret, linkParams);
    const accountState = await stripeV2Get(`/v2/core/accounts/${accountId}?include[0]=configuration.recipient&include[1]=requirements`, secret);
    const transfersStatus = accountState.configuration?.recipient?.capabilities?.stripe_balance?.stripe_transfers?.status ?? 'pending';
    const transfersEnabled = transfersStatus === 'active';
    const requirementsDue = (accountState.requirements?.entries ?? [])
      .filter((entry: Record<string, unknown>) => (entry.minimum_deadline as Record<string, unknown> | undefined)?.status === 'currently_due')
      .map((entry: Record<string, unknown>) => String(entry.id ?? entry.requirement ?? 'requirement'));
    await admin.from('company_payment_accounts').update({
      stripe_account_status: transfersEnabled ? 'active' : 'onboarding',
      details_submitted: transfersEnabled,
      charges_enabled: false,
      payouts_enabled: transfersEnabled,
      transfers_enabled: transfersEnabled,
      requirements_due: requirementsDue,
      updated_at: new Date().toISOString(),
    }).eq('company_id', company.id);

    return json({ url: link.url, account_id: accountId });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : 'Não foi possível iniciar a conexão com a Stripe.' }, 500);
  }
});
