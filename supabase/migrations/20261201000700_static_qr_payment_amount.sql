-- O QR permanente mantém o mesmo código, mas a empresa pode atualizar
-- quantos pontos cada compra paga concede. O código impresso passa a iniciar
-- uma cobrança individual por cliente, com valor informado pelo próprio cliente.
BEGIN;

ALTER TABLE public.payment_qr_sessions
  ADD COLUMN IF NOT EXISTS force_loyalty_points boolean NOT NULL DEFAULT false;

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
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Usuário não autenticado'; END IF;
  IF p_points IS NULL OR p_points <= 0 OR p_points > 100000 THEN
    RAISE EXCEPTION 'Informe entre 1 e 100.000 pontos';
  END IF;

  SELECT id INTO v_company_id
  FROM public.companies
  WHERE owner_id = v_user_id AND active = true
  LIMIT 1
  FOR UPDATE;
  IF v_company_id IS NULL THEN RAISE EXCEPTION 'Nenhuma empresa ativa encontrada para este usuário'; END IF;

  SELECT * INTO v_qr
  FROM public.qr_codes
  WHERE company_id = v_company_id AND is_static = true AND active = true
  LIMIT 1
  FOR UPDATE;

  IF FOUND THEN
    v_reused := true;
    UPDATE public.qr_codes SET points = p_points
    WHERE id = v_qr.id
    RETURNING * INTO v_qr;
  ELSE
    INSERT INTO public.qr_codes (company_id, code, points, active, expires_at, is_static)
    VALUES (v_company_id, gen_random_uuid(), p_points, true, NULL, true)
    RETURNING * INTO v_qr;
  END IF;

  RETURN jsonb_build_object(
    'id', v_qr.id, 'code', v_qr.code, 'points', v_qr.points,
    'expires_at', v_qr.expires_at, 'is_static', v_qr.is_static, 'reused', v_reused
  );
END;
$function$;
REVOKE ALL ON FUNCTION public.create_static_qr_code(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_static_qr_code(integer) TO authenticated;

COMMIT;
