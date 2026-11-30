-- Migração do provedor de pagamentos do Plim para Stripe Connect.
-- A migração anterior cria a estrutura genérica de pagamentos; esta substitui o provedor e o webhook.
BEGIN;

ALTER TABLE public.company_payment_accounts
  ADD COLUMN IF NOT EXISTS stripe_account_id text,
  ADD COLUMN IF NOT EXISTS stripe_account_status text NOT NULL DEFAULT 'not_started',
  ADD COLUMN IF NOT EXISTS details_submitted boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS charges_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS payouts_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS transfers_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS requirements_due jsonb NOT NULL DEFAULT '[]'::jsonb;

CREATE UNIQUE INDEX IF NOT EXISTS company_payment_accounts_stripe_account_idx
  ON public.company_payment_accounts(stripe_account_id)
  WHERE stripe_account_id IS NOT NULL;

ALTER TABLE public.company_payment_accounts ALTER COLUMN provider SET DEFAULT 'stripe';
UPDATE public.company_payment_accounts SET provider='stripe', updated_at=now();

ALTER TABLE public.payments ALTER COLUMN provider SET DEFAULT 'stripe';
UPDATE public.payments SET provider='stripe' WHERE provider IS DISTINCT FROM 'stripe';
ALTER TABLE public.payments ADD COLUMN IF NOT EXISTS source_type text NOT NULL DEFAULT 'offer_purchase';

-- O ID do PaymentIntent é armazenado em provider_order_id para preservar compatibilidade
-- com as telas de histórico já existentes.
CREATE INDEX IF NOT EXISTS payments_provider_order_idx ON public.payments(provider_order_id);

DROP FUNCTION IF EXISTS public.process_pagarme_payment_event(text,text,text,text,jsonb);

CREATE OR REPLACE FUNCTION public.process_stripe_payment_event(
  p_event_id text,
  p_event_type text,
  p_provider_order_id text,
  p_provider_charge_id text DEFAULT NULL,
  p_payload jsonb DEFAULT '{}'::jsonb
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, auth AS $$
DECLARE
  v_payment public.payments%ROWTYPE;
  v_account public.loyalty_accounts%ROWTYPE;
  v_event_id uuid;
  v_reversed_points integer := 0;
  v_full_refund boolean := false;
  v_dispute_status text;
BEGIN
  INSERT INTO public.payment_webhook_events(provider_event_id,event_type,provider_order_id,payload)
  VALUES (p_event_id,p_event_type,p_provider_order_id,coalesce(p_payload,'{}'::jsonb))
  ON CONFLICT (provider_event_id) DO NOTHING
  RETURNING id INTO v_event_id;
  IF v_event_id IS NULL THEN
    RETURN jsonb_build_object('ok',true,'duplicate',true);
  END IF;

  SELECT * INTO v_payment FROM public.payments
   WHERE provider_order_id = p_provider_order_id FOR UPDATE;
  IF NOT FOUND THEN
    UPDATE public.payment_webhook_events SET processed_at=now() WHERE id=v_event_id;
    RETURN jsonb_build_object('ok',false,'reason','payment_not_found');
  END IF;

  IF p_event_type='payment_intent.succeeded' AND v_payment.status <> 'paid' THEN
    UPDATE public.payments SET status='paid', provider_charge_id=coalesce(p_provider_charge_id,provider_charge_id),
      paid_at=coalesce(paid_at,now()), updated_at=now() WHERE id=v_payment.id;
    IF v_payment.points_reward > 0 THEN
      INSERT INTO public.loyalty_accounts(company_id,customer_id,points)
      VALUES(v_payment.company_id,v_payment.customer_id,0)
      ON CONFLICT(company_id,customer_id) DO NOTHING;
      SELECT * INTO v_account FROM public.loyalty_accounts
       WHERE company_id=v_payment.company_id AND customer_id=v_payment.customer_id FOR UPDATE;
      UPDATE public.loyalty_accounts SET points=points+v_payment.points_reward, updated_at=now()
       WHERE id=v_account.id;
      INSERT INTO public.loyalty_transactions(loyalty_account_id,customer_id,company_id,type,points,description)
      VALUES(v_account.id,v_payment.customer_id,v_payment.company_id,'earn',v_payment.points_reward,
        CASE WHEN v_payment.source_type='in_store_loyalty' THEN 'Pontos por pagamento no estabelecimento' ELSE 'Pontos pela compra da oferta: '||v_payment.offer_title_snapshot END);
    END IF;

  ELSIF p_event_type='payment_intent.payment_failed' THEN
    UPDATE public.payments SET status='failed', updated_at=now()
      WHERE id=v_payment.id AND status IN ('creating','pending');

  ELSIF p_event_type='payment_intent.canceled' THEN
    UPDATE public.payments SET status='canceled', updated_at=now()
      WHERE id=v_payment.id AND status IN ('creating','pending','failed');

  ELSIF p_event_type='charge.refunded' THEN
    v_full_refund := coalesce((p_payload->'data'->'object'->>'refunded')::boolean,false)
      OR coalesce((p_payload->'data'->'object'->>'amount_refunded')::bigint,0)
         >= coalesce((p_payload->'data'->'object'->>'amount')::bigint,1);
    IF v_full_refund THEN
      UPDATE public.payments SET status='refunded', refunded_at=coalesce(refunded_at,now()), updated_at=now()
        WHERE id=v_payment.id AND status <> 'refunded';
      IF v_payment.status='paid' AND v_payment.points_reward > 0 THEN
        SELECT * INTO v_account FROM public.loyalty_accounts
         WHERE company_id=v_payment.company_id AND customer_id=v_payment.customer_id FOR UPDATE;
        IF FOUND THEN
          v_reversed_points := least(v_payment.points_reward, v_account.points);
          IF v_reversed_points > 0 THEN
            UPDATE public.loyalty_accounts SET points=points-v_reversed_points,updated_at=now()
              WHERE id=v_account.id;
            INSERT INTO public.loyalty_transactions(loyalty_account_id,customer_id,company_id,type,points,description)
            VALUES(v_account.id,v_payment.customer_id,v_payment.company_id,'redeem',-v_reversed_points,
              CASE WHEN v_payment.source_type='in_store_loyalty' THEN 'Estorno de pontos por reembolso no estabelecimento' ELSE 'Estorno de pontos por reembolso da oferta: '||v_payment.offer_title_snapshot END);
          END IF;
        END IF;
      END IF;
    END IF;

  ELSIF p_event_type='charge.dispute.created' THEN
    UPDATE public.payments SET status='chargeback', updated_at=now() WHERE id=v_payment.id AND status='paid';

  ELSIF p_event_type='charge.dispute.closed' THEN
    v_dispute_status := p_payload->'data'->'object'->>'status';
    IF v_dispute_status='won' THEN
      UPDATE public.payments SET status='paid', updated_at=now() WHERE id=v_payment.id AND status='chargeback';
    ELSIF v_dispute_status='lost' THEN
      UPDATE public.payments SET status='chargeback', updated_at=now() WHERE id=v_payment.id;
      IF v_payment.status IN ('paid','chargeback') AND v_payment.points_reward > 0 THEN
        SELECT * INTO v_account FROM public.loyalty_accounts
         WHERE company_id=v_payment.company_id AND customer_id=v_payment.customer_id FOR UPDATE;
        IF FOUND THEN
          v_reversed_points := least(v_payment.points_reward, v_account.points);
          IF v_reversed_points > 0 THEN
            UPDATE public.loyalty_accounts SET points=points-v_reversed_points,updated_at=now()
              WHERE id=v_account.id;
            INSERT INTO public.loyalty_transactions(loyalty_account_id,customer_id,company_id,type,points,description)
            VALUES(v_account.id,v_payment.customer_id,v_payment.company_id,'redeem',-v_reversed_points,
              CASE WHEN v_payment.source_type='in_store_loyalty' THEN 'Estorno de pontos por contestação de pagamento no estabelecimento' ELSE 'Estorno de pontos por contestação da compra: '||v_payment.offer_title_snapshot END);
          END IF;
        END IF;
      END IF;
    END IF;
  END IF;

  UPDATE public.payment_webhook_events SET processed_at=now() WHERE id=v_event_id;
  RETURN jsonb_build_object('ok',true,'payment_id',v_payment.id);
END; $$;

REVOKE ALL ON FUNCTION public.process_stripe_payment_event(text,text,text,text,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_stripe_payment_event(text,text,text,text,jsonb) TO service_role;

COMMIT;
