import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { stripeV2Get } from '../_shared/stripe.ts';
const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
Deno.serve(async (req) => {
 if (req.method==='OPTIONS') return new Response('ok',{headers:cors}); if(req.method!=='POST') return json({error:'Método não permitido.'},405);
 const url=Deno.env.get('SUPABASE_URL')!; const admin=createClient(url,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
 try { const userClient=createClient(url,Deno.env.get('SUPABASE_ANON_KEY')!,{global:{headers:{Authorization:req.headers.get('Authorization')??''}}}); const {data:{user},error:authError}=await userClient.auth.getUser(); if(authError||!user) return json({error:'Faça login novamente.'},401);
  const body=await req.json(); const amount=Number(body.amount_cents); if(!Number.isSafeInteger(amount)||amount<100||amount>99999900) return json({error:'Informe um valor entre R$ 1,00 e R$ 999.999,00.'},400);
  let company:any=null; let points=Number(body.points_reward);
  const staticCode=String(body.static_qr_code??'').trim();
  if(staticCode){
   if(!/^[0-9a-f-]{36}$/i.test(staticCode)) return json({error:'QR Code permanente inválido.'},400);
   const {data:qr,error:qrError}=await admin.from('qr_codes').select('id,company_id,points,active,expires_at,is_static').eq('code',staticCode).maybeSingle();
   if(qrError) throw qrError;
   if(!qr||qr.is_static!==true||qr.active!==true||qr.expires_at!==null) return json({error:'Este QR Code permanente não está disponível.'},404);
   points=Number(qr.points);
   const {data:foundCompany}=await admin.from('companies').select('id,name,active').eq('id',qr.company_id).maybeSingle();
   company=foundCompany;
  } else {
   if(!Number.isSafeInteger(points)||points<0||points>100000) return json({error:'Quantidade de pontos inválida.'},400);
   const {data:foundCompany}=await admin.from('companies').select('id,name,active').eq('owner_id',user.id).maybeSingle();
   company=foundCompany;
  }
  if(!company||!company.active) return json({error:'Empresa ativa não encontrada.'},403);
  const {data:account}=await admin.from('company_payment_accounts').select('stripe_account_id,transfers_enabled').eq('company_id',company.id).maybeSingle(); if(!account?.stripe_account_id) return json({error:'Conecte a conta Stripe da empresa antes de gerar cobranças.'},409);
  const secret=(Deno.env.get('STRIPE_SECRET_KEY')??'').trim(); if(!/^(sk|rk)_(test|live)_/.test(secret)) return json({error:'Configure STRIPE_SECRET_KEY no Supabase Secrets.'},503);
  const connected=await stripeV2Get(`/v2/core/accounts/${account.stripe_account_id}?include[0]=configuration.recipient&include[1]=requirements`,secret);
  const transfersEnabled=connected.configuration?.recipient?.capabilities?.stripe_balance?.stripe_transfers?.status==='active';
  if(!transfersEnabled) return json({error:'A conta Stripe da empresa ainda não está habilitada para receber repasses.'},409);
  const {data:session,error}=await admin.from('payment_qr_sessions').insert({company_id:company.id,created_by:user.id,amount_cents:amount,points_reward:points,force_loyalty_points:!!staticCode}).select('token,expires_at').single(); if(error||!session) throw new Error(error?.message??'Não foi possível criar o QR Code.');
  return json({session:{token:session.token,expires_at:session.expires_at,qr_data:`plim-pay:${session.token}`,amount_cents:amount,points_reward:points,company_name:company.name}});
 } catch(e){return json({error:e instanceof Error?e.message:'Erro ao criar QR Code.'},500);}
});
