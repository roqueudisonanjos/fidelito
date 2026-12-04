-- Reutiliza o QR permanente ativo da empresa, evitando gerar códigos diferentes
-- toda vez que a tela de impressão for aberta. QR temporário permanece inalterado.
CREATE OR REPLACE FUNCTION public.create_static_qr_code(p_points integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_company_id uuid;
  v_qr public.qr_codes%ROWTYPE;
  v_reused boolean := false;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Usuário não autenticado';
  END IF;
  IF p_points IS NULL OR p_points <= 0 THEN
    RAISE EXCEPTION 'Quantidade de pontos inválida';
  END IF;

  -- O bloqueio da linha da empresa serializa chamadas simultâneas de criação.
  SELECT id INTO v_company_id
  FROM public.companies
  WHERE owner_id = v_user_id AND active = true
  LIMIT 1
  FOR UPDATE;

  IF v_company_id IS NULL THEN
    RAISE EXCEPTION 'Nenhuma empresa ativa encontrada para este usuário';
  END IF;

  SELECT * INTO v_qr
  FROM public.qr_codes
  WHERE company_id = v_company_id
    AND is_static = true
    AND active = true
  LIMIT 1;

  IF FOUND THEN
    v_reused := true;
  ELSE
    INSERT INTO public.qr_codes (company_id, code, points, active, expires_at, is_static)
    VALUES (v_company_id, gen_random_uuid(), p_points, true, NULL, true)
    RETURNING * INTO v_qr;
  END IF;

  RETURN jsonb_build_object(
    'id', v_qr.id,
    'code', v_qr.code,
    'points', v_qr.points,
    'expires_at', v_qr.expires_at,
    'is_static', v_qr.is_static,
    'reused', v_reused
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.create_static_qr_code(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_static_qr_code(integer) TO authenticated;


-- Permite que o QR permanente credite pontos diretamente a cada cliente,
-- uma vez por cliente. QR temporário continua sendo globalmente de uso único.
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
  v_is_static boolean;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Usuário não autenticado';
  END IF;

  SELECT * INTO v_qr
  FROM public.qr_codes
  WHERE code = p_code
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'QR Code não encontrado'; END IF;
  IF v_qr.active IS DISTINCT FROM true THEN RAISE EXCEPTION 'QR Code inativo'; END IF;
  IF v_qr.expires_at IS NOT NULL AND v_qr.expires_at <= now() THEN
    RAISE EXCEPTION 'QR Code expirado';
  END IF;
  IF v_qr.points IS NULL OR v_qr.points <= 0 THEN
    RAISE EXCEPTION 'Quantidade de pontos inválida';
  END IF;

  v_is_static := COALESCE(v_qr.is_static, false);
  SELECT * INTO v_company
  FROM public.companies
  WHERE id = v_qr.company_id AND active = true;
  IF NOT FOUND THEN RAISE EXCEPTION 'Esta empresa não está disponível'; END IF;
  IF v_company.owner_id = v_user_id THEN
    RAISE EXCEPTION 'O proprietário da empresa não pode utilizar o próprio QR Code';
  END IF;

  IF v_is_static THEN
    IF EXISTS (
      SELECT 1 FROM public.loyalty_transactions lt
      WHERE lt.qr_code_id = v_qr.id AND lt.customer_id = v_user_id
        AND lt.type = 'earn'
    ) THEN
      RAISE EXCEPTION 'Você já utilizou este QR Code permanente';
    END IF;
  ELSE
    IF v_qr.used_at IS NOT NULL THEN
      RAISE EXCEPTION 'QR Code já utilizado';
    END IF;
  END IF;

  INSERT INTO public.loyalty_accounts (company_id, customer_id, points)
  VALUES (v_qr.company_id, v_user_id, 0)
  ON CONFLICT (company_id, customer_id) DO NOTHING;

  SELECT * INTO v_account
  FROM public.loyalty_accounts
  WHERE company_id = v_qr.company_id AND customer_id = v_user_id
  FOR UPDATE;
  IF v_account.left_at IS NOT NULL THEN
    RAISE EXCEPTION 'Você saiu do programa desta empresa. Entre novamente pelo aplicativo para voltar a acumular pontos.';
  END IF;

  UPDATE public.loyalty_accounts
  SET points = points + v_qr.points, updated_at = now()
  WHERE id = v_account.id
  RETURNING * INTO v_account;

  INSERT INTO public.loyalty_transactions (
    loyalty_account_id, customer_id, company_id, type, points, qr_code_id, description
  ) VALUES (
    v_account.id, v_user_id, v_qr.company_id, 'earn', v_qr.points, v_qr.id,
    CASE WHEN v_is_static
      THEN 'Pontos recebidos através de QR Code permanente'
      ELSE 'Pontos recebidos através de QR Code temporário' END
  ) RETURNING * INTO v_transaction;

  IF NOT v_is_static THEN
    UPDATE public.qr_codes
    SET active = false, used_at = now(), used_by = v_user_id
    WHERE id = v_qr.id;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'points_earned', v_qr.points,
    'points', v_qr.points,
    'new_balance', v_account.points,
    'company_id', v_qr.company_id,
    'company_name', v_company.name,
    'qr_code_id', v_qr.id,
    'transaction_id', v_transaction.id,
    'is_static', v_is_static
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.redeem_qr_code(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.redeem_qr_code(uuid) TO authenticated;
