import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' };
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
Deno.serve(async (req)=>{
 if(req.method==='OPTIONS') return new Response('ok',{headers:cors}); if(req.method!=='POST') return json({error:'Método não permitido.'},405);
 const url=Deno.env.get('SUPABASE_URL')!; const admin=createClient(url,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
 try{const client=createClient(url,Deno.env.get('SUPABASE_ANON_KEY')!,{global:{headers:{Authorization:req.headers.get('Authorization')??''}}});const {data:{user},error:authError}=await client.auth.getUser();if(authError||!user)return json({error:'Faça login para continuar.'},401);
  const {data:profile}=await admin.from('profiles').select('role').eq('id',user.id).maybeSingle();if(profile?.role!=='customer')return json({error:'Somente clientes podem pagar esta cobrança.'},403);
  const token=String((await req.json()).token??'').trim();if(!/^[0-9a-f-]{36}$/i.test(token))return json({error:'QR Code inválido.'},400);
  const {data:session}=await admin.from('payment_qr_sessions').select('token,amount_cents,points_reward,status,expires_at,company_id,force_loyalty_points,companies(name,logo_url)').eq('token',token).maybeSingle();if(!session||session.status!=='pending'||new Date(session.expires_at).getTime()<=Date.now())return json({error:'Esta cobrança não está mais disponível. Peça à empresa para gerar outro QR Code.'},404);
  const {data:membership,error:membershipError}=await admin.from('loyalty_accounts').select('id').eq('company_id',session.company_id).eq('customer_id',user.id).is('left_at',null).maybeSingle();if(membershipError)throw membershipError;
  const company=Array.isArray(session.companies)?session.companies[0]:session.companies;return json({session:{token:session.token,amount_cents:session.amount_cents,points_reward:session.points_reward,expires_at:session.expires_at,company_name:company?.name??'Empresa',company_logo_url:company?.logo_url??null,is_loyalty_member:!!membership||session.force_loyalty_points===true}});
 }catch(e){return json({error:e instanceof Error?e.message:'Não foi possível consultar a cobrança.'},500);}
});
