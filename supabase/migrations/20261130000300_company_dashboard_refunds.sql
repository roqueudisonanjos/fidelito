-- Indicadores empresariais por período e suporte seguro a reembolsos Stripe.
BEGIN;

-- Data em que o cliente passou a integrar o programa da empresa.
ALTER TABLE public.loyalty_accounts
  ADD COLUMN IF NOT EXISTS joined_at timestamptz NOT NULL DEFAULT now();

-- Para contas antigas, usa a primeira transação conhecida como aproximação
-- da data de fidelização. Contas sem transação ficam com a data da migração.
UPDATE public.loyalty_accounts la
SET joined_at = COALESCE(
  (SELECT min(lt.created_at) FROM public.loyalty_transactions lt
   WHERE lt.company_id = la.company_id AND lt.customer_id = la.customer_id),
  la.joined_at
);
CREATE INDEX IF NOT EXISTS loyalty_accounts_company_joined_idx
  ON public.loyalty_accounts(company_id, joined_at)
  WHERE left_at IS NULL;

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS refund_status text NOT NULL DEFAULT 'none',
  ADD COLUMN IF NOT EXISTS stripe_refund_id text,
  ADD COLUMN IF NOT EXISTS refund_reason text,
  ADD COLUMN IF NOT EXISTS refunded_amount_cents integer NOT NULL DEFAULT 0;

UPDATE public.payments SET refunded_amount_cents = amount_cents, refund_status = 'succeeded' WHERE status = 'refunded' AND refunded_amount_cents = 0;

ALTER TABLE public.payments DROP CONSTRAINT IF EXISTS payments_refund_status_check;
ALTER TABLE public.payments ADD CONSTRAINT payments_refund_status_check
  CHECK (refund_status IN ('none','processing','pending','succeeded','failed'));
ALTER TABLE public.payments DROP CONSTRAINT IF EXISTS payments_refunded_amount_check;
ALTER TABLE public.payments ADD CONSTRAINT payments_refunded_amount_check
  CHECK (refunded_amount_cents >= 0 AND refunded_amount_cents <= amount_cents);

-- A operação manual de crédito de pontos deixa de estar disponível para clientes autenticados.
REVOKE EXECUTE ON FUNCTION public.award_customer_points(uuid, integer, text) FROM authenticated;


-- O fluxo antigo de QR permanente gerava solicitações de pontos sem pagamento.
-- A partir da adoção do pagamento dentro do Plim, esse fluxo deixa de creditar
-- ou solicitar pontos. QR temporário e QR de pagamento continuam distintos.
CREATE OR REPLACE FUNCTION public.redeem_qr_code(p_code uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_qr public.qr_codes%ROWTYPE;
  v_account public.loyalty_accounts%ROWTYPE;
  v_transaction public.loyalty_transactions%ROWTYPE;
  v_company public.companies%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Usuário não autenticado'; END IF;
  SELECT * INTO v_qr FROM public.qr_codes WHERE code = p_code FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'QR Code não encontrado'; END IF;
  IF v_qr.active IS DISTINCT FROM true THEN RAISE EXCEPTION 'QR Code inativo'; END IF;
  IF v_qr.expires_at IS NOT NULL AND v_qr.expires_at <= now() THEN RAISE EXCEPTION 'QR Code expirado'; END IF;
  IF v_qr.points IS NULL OR v_qr.points <= 0 THEN RAISE EXCEPTION 'Quantidade de pontos inválida'; END IF;
  SELECT * INTO v_company FROM public.companies WHERE id = v_qr.company_id AND active = true;
  IF NOT FOUND THEN RAISE EXCEPTION 'Esta empresa não está disponível'; END IF;
  IF v_company.owner_id = v_user_id THEN RAISE EXCEPTION 'O proprietário da empresa não pode utilizar o próprio QR Code'; END IF;

  IF COALESCE(v_qr.is_static, false) THEN
    RAISE EXCEPTION 'Este QR Code permanente não aceita mais solicitações de pontos. Peça à empresa para gerar um QR Code de pagamento pelo Plim.';
  END IF;

  IF v_qr.used_at IS NOT NULL THEN RAISE EXCEPTION 'QR Code já utilizado'; END IF;
  INSERT INTO public.loyalty_accounts (company_id, customer_id, points)
  VALUES (v_qr.company_id, v_user_id, 0) ON CONFLICT (company_id, customer_id) DO NOTHING;
  SELECT * INTO v_account FROM public.loyalty_accounts
    WHERE company_id = v_qr.company_id AND customer_id = v_user_id FOR UPDATE;
  IF v_account.left_at IS NOT NULL THEN RAISE EXCEPTION 'Você saiu do programa desta empresa. Entre novamente pelo aplicativo para voltar a acumular pontos.'; END IF;
  UPDATE public.loyalty_accounts SET points = points + v_qr.points, updated_at = now()
    WHERE id = v_account.id RETURNING * INTO v_account;
  INSERT INTO public.loyalty_transactions (loyalty_account_id, customer_id, company_id, type, points, qr_code_id, description)
  VALUES (v_account.id, v_user_id, v_qr.company_id, 'earn', v_qr.points, v_qr.id, 'Pontos recebidos através de QR Code')
  RETURNING * INTO v_transaction;
  UPDATE public.qr_codes SET active = false, used_at = now(), used_by = v_user_id WHERE id = v_qr.id;
  RETURN jsonb_build_object('success', true, 'points_earned', v_qr.points, 'new_balance', v_account.points,
    'company_id', v_qr.company_id, 'qr_code_id', v_qr.id, 'transaction_id', v_transaction.id, 'is_static', false);
END;
$function$;
REVOKE ALL ON FUNCTION public.redeem_qr_code(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.redeem_qr_code(uuid) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.request_static_qr_points(uuid) FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.approve_static_qr_points_request(uuid) FROM authenticated;
REVOKE EXECUTE ON FUNCTION public.reject_static_qr_points_request(uuid) FROM authenticated;

COMMIT;
