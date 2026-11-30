-- Pagamentos do Plim via Pagar.me. Mantém o programa de fidelidade existente.
BEGIN;

ALTER TABLE public.company_offers
  ADD COLUMN IF NOT EXISTS price_cents integer,
  ADD COLUMN IF NOT EXISTS points_reward integer NOT NULL DEFAULT 0;

ALTER TABLE public.company_offers
  DROP CONSTRAINT IF EXISTS company_offers_price_cents_check,
  ADD CONSTRAINT company_offers_price_cents_check
    CHECK (price_cents IS NULL OR price_cents > 0),
  DROP CONSTRAINT IF EXISTS company_offers_points_reward_check,
  ADD CONSTRAINT company_offers_points_reward_check
    CHECK (points_reward >= 0 AND points_reward <= 100000);

-- Dados que podem faltar no cadastro atual do cliente. Coletados somente quando
-- necessários para uma compra e atualizáveis pelo próprio usuário.
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS document_number text,
  ADD COLUMN IF NOT EXISTS postal_code text,
  ADD COLUMN IF NOT EXISTS address_line text,
  ADD COLUMN IF NOT EXISTS address_number text,
  ADD COLUMN IF NOT EXISTS address_complement text,
  ADD COLUMN IF NOT EXISTS neighborhood text;

REVOKE UPDATE ON TABLE public.profiles FROM authenticated;
GRANT UPDATE (full_name, whatsapp, city, state, document_number, postal_code,
  address_line, address_number, address_complement, neighborhood, avatar_url,
  customer_interests)
ON TABLE public.profiles TO authenticated;

CREATE OR REPLACE FUNCTION public.update_my_payment_profile(
  p_document_number text, p_postal_code text, p_address_line text,
  p_address_number text, p_address_complement text, p_neighborhood text
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Usuário não autenticado.'; END IF;
  UPDATE public.profiles SET
    document_number = NULLIF(regexp_replace(coalesce(p_document_number,''),'[^0-9]','','g'),''),
    postal_code = NULLIF(regexp_replace(coalesce(p_postal_code,''),'[^0-9]','','g'),''),
    address_line = NULLIF(btrim(coalesce(p_address_line,'')),''),
    address_number = NULLIF(btrim(coalesce(p_address_number,'')),''),
    address_complement = NULLIF(btrim(coalesce(p_address_complement,'')),''),
    neighborhood = NULLIF(btrim(coalesce(p_neighborhood,'')),'')
  WHERE id=auth.uid() AND role='customer';
  IF NOT FOUND THEN RAISE EXCEPTION 'Perfil de cliente não encontrado.'; END IF;
END; $$;
REVOKE ALL ON FUNCTION public.update_my_payment_profile(text,text,text,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_my_payment_profile(text,text,text,text,text,text) TO authenticated;

CREATE TABLE IF NOT EXISTS public.company_payment_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id uuid NOT NULL UNIQUE REFERENCES public.companies(id) ON DELETE CASCADE,
  provider text NOT NULL DEFAULT 'pagarme',
  recipient_id text,
  recipient_status text NOT NULL DEFAULT 'not_started',
  legal_document text,
  legal_name text,
  onboarding_url text,
  onboarding_metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  company_id uuid NOT NULL REFERENCES public.companies(id) ON DELETE RESTRICT,
  offer_id uuid REFERENCES public.company_offers(id) ON DELETE SET NULL,
  provider text NOT NULL DEFAULT 'pagarme',
  provider_order_id text UNIQUE,
  provider_charge_id text,
  status text NOT NULL DEFAULT 'creating'
    CHECK (status IN ('creating','pending','paid','failed','canceled','refunded','chargeback')),
  payment_method text NOT NULL DEFAULT 'pix',
  amount_cents integer NOT NULL CHECK (amount_cents > 0),
  company_amount_cents integer NOT NULL CHECK (company_amount_cents >= 0),
  plim_commission_cents integer NOT NULL CHECK (plim_commission_cents >= 0),
  points_reward integer NOT NULL DEFAULT 0 CHECK (points_reward >= 0),
  offer_title_snapshot text NOT NULL,
  customer_name_snapshot text,
  pix_qr_code text,
  pix_qr_code_url text,
  pix_expires_at timestamptz,
  paid_at timestamptz,
  refunded_at timestamptz,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS payments_customer_created_idx
  ON public.payments(customer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS payments_company_created_idx
  ON public.payments(company_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.payment_webhook_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_event_id text UNIQUE,
  event_type text NOT NULL,
  provider_order_id text,
  payload jsonb NOT NULL,
  processed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.company_payment_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_webhook_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS company_payment_accounts_owner_read ON public.company_payment_accounts;
CREATE POLICY company_payment_accounts_owner_read ON public.company_payment_accounts
  FOR SELECT TO authenticated USING (EXISTS (
    SELECT 1 FROM public.companies c WHERE c.id = company_id AND c.owner_id = auth.uid()
  ));
DROP POLICY IF EXISTS payments_customer_read ON public.payments;
CREATE POLICY payments_customer_read ON public.payments
  FOR SELECT TO authenticated USING (customer_id = auth.uid());
DROP POLICY IF EXISTS payments_company_read ON public.payments;
CREATE POLICY payments_company_read ON public.payments
  FOR SELECT TO authenticated USING (EXISTS (
    SELECT 1 FROM public.companies c WHERE c.id = company_id AND c.owner_id = auth.uid()
  ));

GRANT SELECT ON public.company_payment_accounts, public.payments TO authenticated;
REVOKE ALL ON public.payment_webhook_events FROM anon, authenticated;
GRANT ALL ON public.company_payment_accounts, public.payments,
  public.payment_webhook_events TO service_role;

-- O evento é idempotente: uma compra só gera pontos uma vez, mesmo com webhook repetido.
CREATE OR REPLACE FUNCTION public.process_pagarme_payment_event(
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

  IF p_event_type IN ('order.paid','charge.paid') AND v_payment.status <> 'paid' THEN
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
        'Pontos pela compra da oferta: '||v_payment.offer_title_snapshot);
    END IF;
  ELSIF p_event_type IN ('order.payment_failed','charge.payment_failed') THEN
    UPDATE public.payments SET status='failed', updated_at=now() WHERE id=v_payment.id AND status='pending';
  ELSIF p_event_type IN ('order.canceled','charge.refunded') THEN
    UPDATE public.payments SET status=CASE WHEN p_event_type='charge.refunded' THEN 'refunded' ELSE 'canceled' END,
      refunded_at=CASE WHEN p_event_type='charge.refunded' THEN now() ELSE refunded_at END,
      updated_at=now() WHERE id=v_payment.id;
    -- Estorno de pontos exige ledger compensatório e não deve apagar o histórico.
    IF p_event_type='charge.refunded' AND v_payment.status='paid' AND v_payment.points_reward > 0 THEN
      SELECT * INTO v_account FROM public.loyalty_accounts
       WHERE company_id=v_payment.company_id AND customer_id=v_payment.customer_id FOR UPDATE;
      IF FOUND THEN
        v_reversed_points := least(v_payment.points_reward, v_account.points);
        IF v_reversed_points > 0 THEN
          UPDATE public.loyalty_accounts SET points=points-v_reversed_points,updated_at=now()
            WHERE id=v_account.id;
          INSERT INTO public.loyalty_transactions(loyalty_account_id,customer_id,company_id,type,points,description)
          VALUES(v_account.id,v_payment.customer_id,v_payment.company_id,'redeem',-v_reversed_points,
            'Estorno de pontos por reembolso da oferta: '||v_payment.offer_title_snapshot);
        END IF;
      END IF;
    END IF;
  END IF;
  UPDATE public.payment_webhook_events SET processed_at=now() WHERE id=v_event_id;
  RETURN jsonb_build_object('ok',true,'payment_id',v_payment.id);
END; $$;

REVOKE ALL ON FUNCTION public.process_pagarme_payment_event(text,text,text,text,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_pagarme_payment_event(text,text,text,text,jsonb) TO service_role;
COMMIT;
