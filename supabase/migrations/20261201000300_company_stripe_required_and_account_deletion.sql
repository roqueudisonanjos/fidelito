-- Corrige o encerramento de empresas e exige Stripe ativa para operações de pontos manuais.
BEGIN;

-- A função criada em 16/11 exigia que a empresa fosse desativada manualmente
-- antes do encerramento. O app permite encerrar diretamente, então a própria
-- rotina deve desativar a empresa e notificar seus clientes na mesma transação.
CREATE OR REPLACE FUNCTION public.prepare_company_account_deletion(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_company_ids uuid[];
  v_company_count integer;
  v_customer_count integer;
BEGIN
  SELECT array_agg(id), count(*)::integer
    INTO v_company_ids, v_company_count
  FROM public.companies
  WHERE owner_id = p_user_id;

  IF v_company_ids IS NULL OR cardinality(v_company_ids) = 0 THEN
    RETURN jsonb_build_object('success', true, 'companies_deactivated', 0, 'customers_notified', 0);
  END IF;

  INSERT INTO public.user_notifications (user_id, company_id, title, message, notification_type)
  SELECT DISTINCT la.customer_id, c.id,
    'Programa de fidelidade encerrado',
    'A empresa ' || c.name || ' encerrou sua conta no Plim. O programa foi desativado e o saldo de pontos desta empresa foi zerado. Sua participação foi encerrada.',
    'company_account_closed'
  FROM public.loyalty_accounts la
  JOIN public.companies c ON c.id = la.company_id
  WHERE la.company_id = ANY(v_company_ids) AND la.left_at IS NULL;
  GET DIAGNOSTICS v_customer_count = ROW_COUNT;

  UPDATE public.promotions SET active = false WHERE company_id = ANY(v_company_ids);
  UPDATE public.loyalty_accounts
    SET points = 0, left_at = now(), updated_at = now()
    WHERE company_id = ANY(v_company_ids) AND left_at IS NULL;

  UPDATE public.companies
    SET active = false, deleted_at = now(), owner_id = NULL
    WHERE id = ANY(v_company_ids);

  RETURN jsonb_build_object(
    'success', true,
    'companies_deactivated', v_company_count,
    'customers_notified', v_customer_count
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.prepare_company_account_deletion(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.prepare_company_account_deletion(uuid) TO service_role;

-- QR sessions são registros históricos. A exclusão do titular deve preservar
-- as cobranças e apenas desvincular o usuário que as criou.
ALTER TABLE public.payment_qr_sessions
  ALTER COLUMN created_by DROP NOT NULL;
ALTER TABLE public.payment_qr_sessions
  DROP CONSTRAINT IF EXISTS payment_qr_sessions_created_by_fkey;
ALTER TABLE public.payment_qr_sessions
  ADD CONSTRAINT payment_qr_sessions_created_by_fkey
  FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE SET NULL;

-- Mantém a pontuação manual disponível somente para empresas com a conta
-- Stripe efetivamente habilitada para transferências.
CREATE OR REPLACE FUNCTION public.award_customer_points(
  p_customer_id uuid,
  p_points integer,
  p_description text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_company_id uuid;
  v_account public.loyalty_accounts%ROWTYPE;
  v_transaction_id uuid;
  v_description text;
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Usuário não autenticado.'; END IF;
  IF p_customer_id IS NULL THEN RAISE EXCEPTION 'Cliente inválido.'; END IF;
  IF p_points IS NULL OR p_points <= 0 OR p_points > 10000 THEN
    RAISE EXCEPTION 'A quantidade de pontos deve estar entre 1 e 10.000.';
  END IF;

  SELECT c.id INTO v_company_id
  FROM public.companies c
  WHERE c.owner_id = v_user_id AND c.active = true
  LIMIT 1;
  IF v_company_id IS NULL THEN RAISE EXCEPTION 'Empresa ativa não encontrada para este usuário.'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.company_payment_accounts cpa
    WHERE cpa.company_id = v_company_id
      AND cpa.provider = 'stripe'
      AND cpa.stripe_account_id IS NOT NULL
      AND cpa.transfers_enabled = true
      AND cpa.stripe_account_status = 'active'
  ) THEN
    RAISE EXCEPTION 'Configure e conclua sua conta bancária da Stripe antes de conceder pontos manualmente.';
  END IF;

  SELECT * INTO v_account
  FROM public.loyalty_accounts la
  WHERE la.company_id = v_company_id AND la.customer_id = p_customer_id
  FOR UPDATE;
  IF NOT FOUND OR v_account.left_at IS NOT NULL THEN
    RAISE EXCEPTION 'Este cliente não participa mais da fidelidade da sua empresa.';
  END IF;

  UPDATE public.loyalty_accounts
  SET points = points + p_points, updated_at = now()
  WHERE id = v_account.id
  RETURNING * INTO v_account;

  v_description := 'Pontos adicionados manualmente pela empresa';
  IF NULLIF(trim(coalesce(p_description, '')), '') IS NOT NULL THEN
    v_description := v_description || ': ' || trim(p_description);
  END IF;

  INSERT INTO public.loyalty_transactions (
    loyalty_account_id, customer_id, company_id, type, points, description
  ) VALUES (
    v_account.id, p_customer_id, v_company_id, 'earn', p_points, v_description
  ) RETURNING id INTO v_transaction_id;

  RETURN jsonb_build_object(
    'success', true,
    'points_added', p_points,
    'new_balance', v_account.points,
    'company_id', v_company_id,
    'transaction_id', v_transaction_id
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.award_customer_points(uuid, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.award_customer_points(uuid, integer, text) TO authenticated;

COMMIT;
