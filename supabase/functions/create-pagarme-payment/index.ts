import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Método não permitido.' }, 405);
  try {
    const authHeader = req.headers.get('Authorization') ?? '';
    const url = Deno.env.get('SUPABASE_URL')!;
    const anon = Deno.env.get('SUPABASE_ANON_KEY')!;
    const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
    const userClient = createClient(url, anon, { global: { headers: { Authorization: authHeader } } });
    const { data: { user }, error: authError } = await userClient.auth.getUser();
    if (authError || !user) return json({ error: 'Sessão inválida.' }, 401);

    const { offer_id } = await req.json();
    if (!offer_id) return json({ error: 'Oferta não informada.' }, 400);
    const admin = createClient(url, serviceKey);
    const { data: offer, error: offerError } = await admin.from('company_offers')
      .select('id,company_id,title,price_cents,points_reward,active,ends_at,companies!inner(id,name,active)')
      .eq('id', offer_id).eq('active', true).maybeSingle();
    if (offerError || !offer || !offer.price_cents || !offer.companies?.active) return json({ error: 'Oferta indisponível para pagamento.' }, 404);
    if (offer.ends_at && new Date(offer.ends_at).getTime() < Date.now()) return json({ error: 'Oferta expirada.' }, 400);

    const [{ data: profile }, { data: paymentAccount }] = await Promise.all([
      admin.from('profiles').select('full_name,whatsapp,document_number,postal_code,address_line,address_number,address_complement,neighborhood,city,state').eq('id', user.id).maybeSingle(),
      admin.from('company_payment_accounts').select('recipient_id,recipient_status').eq('company_id', offer.company_id).maybeSingle(),
    ]);
    const required = ['document_number','postal_code','address_line','address_number','neighborhood','city','state'];
    const missing = required.filter((k) => !String(profile?.[k] ?? '').trim());
    if (!profile?.full_name || !user.email || !profile?.whatsapp || missing.length) {
      return json({ error: 'Complete seus dados para pagar.', code: 'CUSTOMER_DATA_REQUIRED', missing_fields: missing }, 200);
    }

    const secret = Deno.env.get('PAGARME_SECRET_KEY');
    if (!secret || !secret.startsWith('sk_test_')) return json({ error: 'Configure PAGARME_SECRET_KEY com uma chave sk_test_ no Supabase Secrets.' }, 503);
    const amount = Number(offer.price_cents);
    const commission = Math.round(amount * 0.03);
    const companyAmount = amount - commission;
    const splitEnabled = Deno.env.get('PAGARME_ENABLE_SPLIT') === 'true';
    if (splitEnabled) return json({ error: 'O simulador de Pix do Pagar.me não permite split. Mantenha PAGARME_ENABLE_SPLIT=false para testar Pix; o split será validado em um cenário de teste separado após o credenciamento PSP.' }, 409);
    if (!paymentAccount?.recipient_id) { /* O Pix sandbox sem split pode ser testado antes do cadastro de recebedores. */ }

    const digits = (v: unknown) => String(v ?? '').replace(/\D/g, '');
    const phone = digits(profile.whatsapp);
    const orderCode = crypto.randomUUID();
    const orderBody: Record<string, unknown> = {
      code: orderCode,
      items: [{ amount, description: String(offer.title).slice(0, 255), quantity: 1, code: String(offer.id) }],
      customer: {
        name: profile.full_name, email: user.email, document: digits(profile.document_number), type: 'individual',
        phones: { mobile_phone: { country_code: '55', area_code: phone.slice(0,2), number: phone.slice(2) } },
        address: { country: 'BR', state: profile.state, city: profile.city, zip_code: digits(profile.postal_code), line_1: `${profile.address_number}, ${profile.address_line}, ${profile.neighborhood}`, line_2: profile.address_complement ?? '' },
      },
      payments: [{ payment_method: 'pix', pix: { expires_in: 1800 } }],
      metadata: { plim_payment_code: orderCode, offer_id: offer.id, company_id: offer.company_id, customer_id: user.id },
    };

    // IMPORTANTE: o simulador de PIX Pagar.me não aceita split. Em sandbox
    // padrão o fluxo testa o Pix; split fica desativado até teste compatível.
    const basic = btoa(`${secret}:`);
    const response = await fetch('https://api.pagar.me/core/v5/orders', { method: 'POST', headers: { Authorization: `Basic ${basic}`, 'Content-Type': 'application/json', Accept: 'application/json' }, body: JSON.stringify(orderBody) });
    const result = await response.json();
    if (!response.ok) return json({ error: result.message ?? 'Falha ao criar pedido no Pagar.me.', details: result }, 502);
    const charge = result.charges?.[0];
    const lastTx = charge?.last_transaction ?? {};
    const { data: payment, error: insertError } = await admin.from('payments').insert({
      customer_id: user.id, company_id: offer.company_id, offer_id: offer.id, provider_order_id: result.id,
      provider_charge_id: charge?.id ?? null, status: 'pending',
      payment_method: 'pix', amount_cents: amount, company_amount_cents: companyAmount,
      plim_commission_cents: commission, points_reward: offer.points_reward ?? 0,
      offer_title_snapshot: offer.title, customer_name_snapshot: profile.full_name,
      pix_qr_code: lastTx.qr_code ?? null, pix_qr_code_url: lastTx.qr_code_url ?? null,
      pix_expires_at: lastTx.expires_at ?? null, metadata: { sandbox_split_enabled: false, pagarme_response_status: result.status, split_note: 'Pix sandbox sem split; percentuais são somente referência financeira para validação do fluxo.' },
    }).select('id,status,pix_qr_code,pix_qr_code_url,pix_expires_at,amount_cents,points_reward').single();
    if (insertError) return json({ error: 'Pedido criado, mas não foi possível registrar no Plim. Contate o suporte.', provider_order_id: result.id }, 500);
    return json({ payment });
  } catch (e) { return json({ error: e instanceof Error ? e.message : 'Erro inesperado.' }, 500); }
});
