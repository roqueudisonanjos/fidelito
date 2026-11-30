import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { stripeV2Get } from '../_shared/stripe.ts';

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Método não permitido.' }, 405);
  try {
    const url = Deno.env.get('SUPABASE_URL')!;
    const userClient = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
      global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    });
    const { data: { user }, error } = await userClient.auth.getUser();
    if (error || !user) return json({ error: 'Sessão inválida.' }, 401);
    const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
    const { data: company } = await admin.from('companies').select('id').eq('owner_id', user.id).maybeSingle();
    if (!company) return json({ account: null });
    const { data: row } = await admin.from('company_payment_accounts').select('stripe_account_id').eq('company_id', company.id).maybeSingle();
    if (!row?.stripe_account_id) return json({ account: null });
    const secret = Deno.env.get('STRIPE_SECRET_KEY') ?? '';
    if (!secret.startsWith('sk_test_') && !secret.startsWith('rk_live')) return json({ error: 'Configure STRIPE_SECRET_KEY no Supabase Secrets.' }, 503);
    const account = await stripeV2Get(`/v2/core/accounts/${row.stripe_account_id}?include[0]=configuration.recipient&include[1]=requirements`, secret);
    const transfersEnabled = account.configuration?.recipient?.capabilities?.stripe_balance?.stripe_transfers?.status === 'active';
    const detailsSubmitted = transfersEnabled;
    const requirementsDue = (account.requirements?.entries ?? [])
      .filter((entry: Record<string, unknown>) => (entry.minimum_deadline as Record<string, unknown> | undefined)?.status === 'currently_due')
      .map((entry: Record<string, unknown>) => String(entry.id ?? entry.requirement ?? 'requirement'));
    const status = detailsSubmitted && transfersEnabled ? 'active' : 'onboarding';
    const { error: updateError } = await admin.from('company_payment_accounts').update({
      stripe_account_status: status,
      details_submitted: detailsSubmitted,
      charges_enabled: false,
      payouts_enabled: transfersEnabled,
      transfers_enabled: transfersEnabled,
      requirements_due: requirementsDue,
      updated_at: new Date().toISOString(),
    }).eq('company_id', company.id);
    if (updateError) throw updateError;
    return json({ account: {
      stripe_account_id: row.stripe_account_id,
      stripe_account_status: status,
      details_submitted: detailsSubmitted,
      charges_enabled: false,
      payouts_enabled: transfersEnabled,
      transfers_enabled: transfersEnabled,
      requirements_due: requirementsDue,
    } });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : 'Não foi possível consultar a conta Stripe.' }, 500);
  }
});
