BEGIN;

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS refund_request_status text NOT NULL DEFAULT 'none',
  ADD COLUMN IF NOT EXISTS refund_request_reason text,
  ADD COLUMN IF NOT EXISTS refund_requested_at timestamptz,
  ADD COLUMN IF NOT EXISTS refund_decided_at timestamptz,
  ADD COLUMN IF NOT EXISTS refund_decision_reason text;

ALTER TABLE public.payments DROP CONSTRAINT IF EXISTS payments_refund_request_status_check;
ALTER TABLE public.payments ADD CONSTRAINT payments_refund_request_status_check
  CHECK (refund_request_status IN ('none', 'requested', 'approved', 'rejected'));
CREATE INDEX IF NOT EXISTS payments_company_refund_requests_idx
  ON public.payments(company_id, refund_request_status, created_at DESC)
  WHERE refund_request_status = 'requested';

-- A empresa só pode recusar solicitações de pagamentos próprios e pendentes.
CREATE OR REPLACE FUNCTION public.reject_payment_refund_request(p_payment_id uuid, p_reason text DEFAULT '')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_payment public.payments%ROWTYPE;
  v_company public.companies%ROWTYPE;
  v_reason text := left(trim(coalesce(p_reason, '')), 500);
BEGIN
  IF v_user_id IS NULL THEN RAISE EXCEPTION 'Usuário não autenticado.'; END IF;
  SELECT * INTO v_payment FROM public.payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Pagamento não encontrado.'; END IF;
  SELECT * INTO v_company FROM public.companies WHERE id = v_payment.company_id AND owner_id = v_user_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Este pagamento não pertence à sua empresa.'; END IF;
  IF v_payment.refund_request_status <> 'requested' THEN RAISE EXCEPTION 'Não existe solicitação pendente para este pagamento.'; END IF;

  UPDATE public.payments SET refund_request_status = 'rejected',
    refund_decided_at = now(), refund_decision_reason = nullif(v_reason, ''), updated_at = now()
  WHERE id = p_payment_id;

  INSERT INTO public.user_notifications(user_id, company_id, title, message, notification_type)
  VALUES(v_payment.customer_id, v_company.id, 'Solicitação de reembolso recusada',
    'A empresa recusou sua solicitação de reembolso.' || CASE WHEN v_reason <> '' THEN ' Motivo: ' || v_reason ELSE '' END,
    'refund_rejected');
  RETURN jsonb_build_object('success', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.reject_payment_refund_request(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reject_payment_refund_request(uuid, text) TO authenticated;

COMMIT;
