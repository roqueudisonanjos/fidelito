-- Cria códigos estáticos independentes para permitir imprimir até quatro
-- QR Codes com quantidades de pontos diferentes na mesma folha.
BEGIN;

CREATE OR REPLACE FUNCTION public.create_static_qr_code_for_print(p_points integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_company_id uuid;
  v_qr public.qr_codes%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Usuário não autenticado';
  END IF;
  IF p_points IS NULL OR p_points <= 0 OR p_points > 100000 THEN
    RAISE EXCEPTION 'Informe entre 1 e 100.000 pontos';
  END IF;

  SELECT id INTO v_company_id
  FROM public.companies
  WHERE owner_id = v_user_id AND active = true
  LIMIT 1
  FOR UPDATE;

  IF v_company_id IS NULL THEN
    RAISE EXCEPTION 'Nenhuma empresa ativa encontrada para este usuário';
  END IF;

  INSERT INTO public.qr_codes (company_id, code, points, active, expires_at, is_static)
  VALUES (v_company_id, gen_random_uuid(), p_points, true, NULL, true)
  RETURNING * INTO v_qr;

  RETURN jsonb_build_object(
    'id', v_qr.id,
    'code', v_qr.code,
    'points', v_qr.points,
    'expires_at', v_qr.expires_at,
    'is_static', v_qr.is_static,
    'reused', false
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.create_static_qr_code_for_print(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_static_qr_code_for_print(integer) TO authenticated;

COMMIT;
