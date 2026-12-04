-- Guarda somente o identificador do Customer da Stripe para permitir cartões salvos.
-- Dados completos do cartão permanecem exclusivamente na Stripe.
BEGIN;

CREATE TABLE IF NOT EXISTS public.stripe_customer_profiles (
  customer_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  stripe_customer_id text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.stripe_customer_profiles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.stripe_customer_profiles FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.stripe_customer_profiles TO service_role;

COMMENT ON TABLE public.stripe_customer_profiles IS
  'Mapeia o usuário Plim ao Customer da Stripe. Não armazena dados de cartão.';

COMMIT;
