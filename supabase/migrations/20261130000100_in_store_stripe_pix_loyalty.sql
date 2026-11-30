-- Fluxo presencial: empresa identifica o cliente, informa valor/pontos e gera Pix Stripe.
BEGIN;

CREATE TABLE IF NOT EXISTS public.customer_payment_qr_tokens (
  customer_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  token uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '5 minutes'),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS customer_payment_qr_tokens_expiry_idx
  ON public.customer_payment_qr_tokens(expires_at);
ALTER TABLE public.customer_payment_qr_tokens ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.customer_payment_qr_tokens FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.customer_payment_qr_tokens TO service_role;

-- O token é aleatório, curto e só pode ser consultado/emitido pelo próprio cliente via RPC.
CREATE OR REPLACE FUNCTION public.get_my_payment_qr_token()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,auth,pg_temp AS $$
DECLARE v_token uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Usuário não autenticado.'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id=auth.uid() AND role='customer') THEN
    RAISE EXCEPTION 'Somente clientes podem gerar este QR Code.';
  END IF;
  INSERT INTO public.customer_payment_qr_tokens(customer_id,token,expires_at,updated_at)
  VALUES(auth.uid(),gen_random_uuid(),now()+interval '5 minutes',now())
  ON CONFLICT(customer_id) DO UPDATE SET token=gen_random_uuid(),expires_at=now()+interval '5 minutes',updated_at=now()
  RETURNING token INTO v_token;
  RETURN jsonb_build_object('token',v_token,'expires_in_seconds',300);
END; $$;
REVOKE ALL ON FUNCTION public.get_my_payment_qr_token() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_my_payment_qr_token() TO authenticated;

-- Consome o token de forma atômica para impedir que o mesmo QR seja reutilizado.
CREATE OR REPLACE FUNCTION public.consume_customer_payment_qr_token(p_token uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,auth,pg_temp AS $$
DECLARE v_customer_id uuid;
BEGIN
  DELETE FROM public.customer_payment_qr_tokens
   WHERE token=p_token AND expires_at>now()
   RETURNING customer_id INTO v_customer_id;
  RETURN v_customer_id;
END; $$;
REVOKE ALL ON FUNCTION public.consume_customer_payment_qr_token(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.consume_customer_payment_qr_token(uuid) TO service_role;

-- Marca a origem dos novos registros sem alterar os pagamentos antigos vinculados a ofertas.
ALTER TABLE public.payments ADD COLUMN IF NOT EXISTS source_type text NOT NULL DEFAULT 'offer_purchase';
ALTER TABLE public.payments DROP CONSTRAINT IF EXISTS payments_source_type_check;
ALTER TABLE public.payments ADD CONSTRAINT payments_source_type_check
  CHECK (source_type IN ('offer_purchase','in_store_loyalty'));

COMMIT;
