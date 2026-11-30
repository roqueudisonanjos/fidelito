-- QR Code único de pagamento presencial: a empresa gera a cobrança e o cliente a escaneia no Plim.
BEGIN;

DROP FUNCTION IF EXISTS public.get_my_payment_qr_token();
DROP FUNCTION IF EXISTS public.consume_customer_payment_qr_token(uuid);
DROP TABLE IF EXISTS public.customer_payment_qr_tokens;
CREATE TABLE IF NOT EXISTS public.payment_qr_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), token uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL REFERENCES public.companies(id) ON DELETE CASCADE,
  created_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  customer_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT,
  payment_id uuid REFERENCES public.payments(id) ON DELETE SET NULL,
  amount_cents integer NOT NULL CHECK (amount_cents >= 100), points_reward integer NOT NULL DEFAULT 0 CHECK (points_reward >= 0),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','processing','paid','failed','expired','canceled')),
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '10 minutes'), created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS payment_qr_sessions_company_created_idx ON public.payment_qr_sessions(company_id, created_at DESC);
CREATE INDEX IF NOT EXISTS payment_qr_sessions_expiry_idx ON public.payment_qr_sessions(expires_at) WHERE status='pending';
ALTER TABLE public.payment_qr_sessions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.payment_qr_sessions FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.payment_qr_sessions TO service_role;

CREATE OR REPLACE FUNCTION public.claim_payment_qr_session(p_token uuid, p_customer_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,auth,pg_temp AS $$
DECLARE v_session public.payment_qr_sessions%ROWTYPE;
BEGIN
  IF p_customer_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id=p_customer_id AND role='customer') THEN RAISE EXCEPTION 'Somente clientes autenticados podem pagar esta cobrança.'; END IF;
  UPDATE public.payment_qr_sessions SET status='processing',customer_id=p_customer_id,updated_at=now()
   WHERE token=p_token AND status='pending' AND expires_at>now() RETURNING * INTO v_session;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false,'reason','Cobrança indisponível, expirada ou já utilizada.'); END IF;
  RETURN jsonb_build_object('ok',true,'session',to_jsonb(v_session));
END; $$;
REVOKE ALL ON FUNCTION public.claim_payment_qr_session(uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.claim_payment_qr_session(uuid,uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.finish_payment_qr_session(p_token uuid,p_status text,p_payment_id uuid DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 IF p_status NOT IN ('paid','failed','expired','canceled') THEN RAISE EXCEPTION 'Status inválido.'; END IF;
 UPDATE public.payment_qr_sessions SET status=p_status,payment_id=coalesce(p_payment_id,payment_id),updated_at=now() WHERE token=p_token AND status IN ('processing','pending');
END; $$;
REVOKE ALL ON FUNCTION public.finish_payment_qr_session(uuid,text,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.finish_payment_qr_session(uuid,text,uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.process_stripe_payment_event(p_event_id text,p_event_type text,p_provider_order_id text,p_provider_charge_id text DEFAULT NULL,p_payload jsonb DEFAULT '{}'::jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,auth,pg_temp AS $$
DECLARE v_payment public.payments%ROWTYPE; v_account public.loyalty_accounts%ROWTYPE; v_event_id uuid; v_reversed_points integer:=0; v_full_refund boolean:=false; v_dispute_status text; v_company_name text; v_company_owner uuid;
BEGIN
 INSERT INTO public.payment_webhook_events(provider_event_id,event_type,provider_order_id,payload) VALUES(p_event_id,p_event_type,p_provider_order_id,coalesce(p_payload,'{}'::jsonb)) ON CONFLICT(provider_event_id) DO NOTHING RETURNING id INTO v_event_id;
 IF v_event_id IS NULL THEN RETURN jsonb_build_object('ok',true,'duplicate',true); END IF;
 SELECT * INTO v_payment FROM public.payments WHERE provider_order_id=p_provider_order_id FOR UPDATE;
 IF NOT FOUND THEN UPDATE public.payment_webhook_events SET processed_at=now() WHERE id=v_event_id; RETURN jsonb_build_object('ok',false,'reason','payment_not_found'); END IF;
 IF p_event_type='payment_intent.succeeded' AND v_payment.status<>'paid' THEN
  UPDATE public.payments SET status='paid',provider_charge_id=coalesce(p_provider_charge_id,provider_charge_id),paid_at=coalesce(paid_at,now()),updated_at=now() WHERE id=v_payment.id;
  IF v_payment.points_reward>0 THEN
   INSERT INTO public.loyalty_accounts(company_id,customer_id,points) VALUES(v_payment.company_id,v_payment.customer_id,0) ON CONFLICT(company_id,customer_id) DO NOTHING;
   SELECT * INTO v_account FROM public.loyalty_accounts WHERE company_id=v_payment.company_id AND customer_id=v_payment.customer_id FOR UPDATE;
   UPDATE public.loyalty_accounts SET points=points+v_payment.points_reward,updated_at=now() WHERE id=v_account.id;
   INSERT INTO public.loyalty_transactions(loyalty_account_id,customer_id,company_id,type,points,description) VALUES(v_account.id,v_payment.customer_id,v_payment.company_id,'earn',v_payment.points_reward,CASE WHEN v_payment.source_type='in_store_loyalty' THEN 'Pontos por pagamento no estabelecimento' ELSE 'Pontos pela compra da oferta: '||v_payment.offer_title_snapshot END);
  END IF;
  SELECT name,owner_id INTO v_company_name,v_company_owner FROM public.companies WHERE id=v_payment.company_id;
  INSERT INTO public.user_notifications(user_id,company_id,title,message,notification_type) VALUES(v_payment.customer_id,v_payment.company_id,'Pagamento confirmado!','Seu pagamento de R$ '||to_char(v_payment.amount_cents/100.0,'FM999G999G990D00')||' foi confirmado. '||CASE WHEN v_payment.points_reward>0 THEN 'Você recebeu '||v_payment.points_reward||' pontos no programa de fidelidade de '||coalesce(v_company_name,'a empresa')||'.' ELSE 'Obrigado por comprar com '||coalesce(v_company_name,'a empresa')||'.' END,'payment_confirmed');
  IF v_company_owner IS NOT NULL THEN INSERT INTO public.user_notifications(user_id,company_id,title,message,notification_type) VALUES(v_company_owner,v_payment.company_id,'Pagamento recebido!','Pagamento de R$ '||to_char(v_payment.amount_cents/100.0,'FM999G999G990D00')||' confirmado de '||coalesce(v_payment.customer_name_snapshot,'um cliente')||'. '||CASE WHEN v_payment.points_reward>0 THEN v_payment.points_reward||' pontos foram creditados ao cliente.' ELSE 'A transação foi concluída.' END,'payment_confirmed'); END IF;
  UPDATE public.payment_qr_sessions SET status='paid',updated_at=now() WHERE payment_id=v_payment.id;
 ELSIF p_event_type='payment_intent.payment_failed' THEN
  UPDATE public.payments SET status='failed',updated_at=now() WHERE id=v_payment.id AND status IN ('creating','pending'); UPDATE public.payment_qr_sessions SET status='failed',updated_at=now() WHERE payment_id=v_payment.id;
 ELSIF p_event_type='payment_intent.canceled' THEN
  UPDATE public.payments SET status='canceled',updated_at=now() WHERE id=v_payment.id AND status IN ('creating','pending','failed'); UPDATE public.payment_qr_sessions SET status='canceled',updated_at=now() WHERE payment_id=v_payment.id;
 ELSIF p_event_type='charge.refunded' THEN
  v_full_refund:=coalesce((p_payload->'data'->'object'->>'refunded')::boolean,false) OR coalesce((p_payload->'data'->'object'->>'amount_refunded')::bigint,0)>=coalesce((p_payload->'data'->'object'->>'amount')::bigint,1);
  IF v_full_refund THEN UPDATE public.payments SET status='refunded',refunded_at=coalesce(refunded_at,now()),updated_at=now() WHERE id=v_payment.id AND status<>'refunded';
   IF v_payment.status='paid' AND v_payment.points_reward>0 THEN SELECT * INTO v_account FROM public.loyalty_accounts WHERE company_id=v_payment.company_id AND customer_id=v_payment.customer_id FOR UPDATE; IF FOUND THEN v_reversed_points:=least(v_payment.points_reward,v_account.points); IF v_reversed_points>0 THEN UPDATE public.loyalty_accounts SET points=points-v_reversed_points,updated_at=now() WHERE id=v_account.id; INSERT INTO public.loyalty_transactions(loyalty_account_id,customer_id,company_id,type,points,description) VALUES(v_account.id,v_payment.customer_id,v_payment.company_id,'redeem',-v_reversed_points,CASE WHEN v_payment.source_type='in_store_loyalty' THEN 'Estorno de pontos por reembolso no estabelecimento' ELSE 'Estorno de pontos por reembolso da oferta: '||v_payment.offer_title_snapshot END); END IF; END IF; END IF;
  END IF;
 ELSIF p_event_type='charge.dispute.created' THEN UPDATE public.payments SET status='chargeback',updated_at=now() WHERE id=v_payment.id AND status='paid';
 ELSIF p_event_type='charge.dispute.closed' THEN v_dispute_status:=p_payload->'data'->'object'->>'status'; IF v_dispute_status='won' THEN UPDATE public.payments SET status='paid',updated_at=now() WHERE id=v_payment.id AND status='chargeback'; ELSIF v_dispute_status='lost' THEN UPDATE public.payments SET status='chargeback',updated_at=now() WHERE id=v_payment.id; IF v_payment.status IN ('paid','chargeback') AND v_payment.points_reward>0 THEN SELECT * INTO v_account FROM public.loyalty_accounts WHERE company_id=v_payment.company_id AND customer_id=v_payment.customer_id FOR UPDATE; IF FOUND THEN v_reversed_points:=least(v_payment.points_reward,v_account.points); IF v_reversed_points>0 THEN UPDATE public.loyalty_accounts SET points=points-v_reversed_points,updated_at=now() WHERE id=v_account.id; INSERT INTO public.loyalty_transactions(loyalty_account_id,customer_id,company_id,type,points,description) VALUES(v_account.id,v_payment.customer_id,v_payment.company_id,'redeem',-v_reversed_points,CASE WHEN v_payment.source_type='in_store_loyalty' THEN 'Estorno de pontos por contestação de pagamento no estabelecimento' ELSE 'Estorno de pontos por contestação da compra: '||v_payment.offer_title_snapshot END); END IF; END IF; END IF; END IF;
 END IF;
 UPDATE public.payment_webhook_events SET processed_at=now() WHERE id=v_event_id; RETURN jsonb_build_object('ok',true,'payment_id',v_payment.id);
END; $$;
REVOKE ALL ON FUNCTION public.process_stripe_payment_event(text,text,text,text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.process_stripe_payment_event(text,text,text,text,jsonb) TO service_role;
COMMIT;
