-- Garante que cadastros empresariais feitos por versões anteriores do app
-- também sejam ativados automaticamente. A função atual com categoria já
-- utiliza active = true; esta atualização cobre a assinatura legada de 6 args.

CREATE OR REPLACE FUNCTION public.create_company(
  p_name text,
  p_description text,
  p_phone text,
  p_address text,
  p_city text,
  p_state text
)
RETURNS public.companies
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_company public.companies;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Usuário não autenticado';
  END IF;
  IF btrim(coalesce(p_name, '')) = '' THEN
    RAISE EXCEPTION 'Nome da empresa é obrigatório';
  END IF;
  IF btrim(coalesce(p_city, '')) = '' THEN
    RAISE EXCEPTION 'Cidade da empresa é obrigatória';
  END IF;
  IF p_state IS NOT NULL AND length(btrim(p_state)) <> 2 THEN
    RAISE EXCEPTION 'Informe uma UF válida com duas letras';
  END IF;
  IF EXISTS (SELECT 1 FROM public.companies c WHERE c.owner_id = auth.uid()) THEN
    RAISE EXCEPTION 'Usuário já possui uma empresa';
  END IF;

  INSERT INTO public.companies (
    owner_id, name, description, phone, address, city, state, active
  ) VALUES (
    auth.uid(), btrim(p_name), nullif(btrim(p_description), ''),
    nullif(btrim(p_phone), ''), nullif(btrim(p_address), ''),
    btrim(p_city), upper(btrim(p_state)), true
  )
  RETURNING * INTO v_company;

  RETURN v_company;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_company(text, text, text, text, text, text)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_company(text, text, text, text, text, text)
  TO authenticated;

NOTIFY pgrst, 'reload schema';
