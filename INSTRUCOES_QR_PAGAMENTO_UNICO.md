# Plim — QR Code único de pagamento presencial

## Como funciona

1. A empresa abre **Gerar QR Code de pagamento**, informa o valor e os pontos.
2. O backend cria uma sessão temporária (10 minutos). O QR Code contém apenas `plim-pay:<token>`; não contém valores confiáveis nem dados pessoais.
3. O cliente entra no Plim, abre **Escanear QR Code** e lê o código apresentado pela empresa.
4. O Plim consulta a cobrança no backend e mostra empresa, valor e pontos.
5. O cliente confirma. O backend vincula a cobrança ao usuário autenticado e cria o Pix na Stripe Connect.
6. O webhook da Stripe confirma o pagamento, credita os pontos uma única vez e cria notificações para cliente e empresa.

O cliente deve escanear o QR Code usando o leitor dentro do Plim. O QR Code atual usa o esquema interno `plim-pay:`; não foi configurado como App Link para abrir diretamente pela câmera nativa do celular.

## Migração nova

Arquivo: `supabase/migrations/20261130000200_single_payment_qr_flow.sql`

Ela:
- remove a tabela e as funções antigas de QR Code de identificação do cliente;
- cria `payment_qr_sessions`, que guarda empresa, valor, pontos, token, validade e estado;
- cria funções protegidas para reservar uma cobrança para um único cliente e finalizar seu estado;
- atualiza `process_stripe_payment_event` para creditar pontos idempotentemente, atualizar a sessão e gerar notificações para cliente e responsável da empresa.

A migração anterior `20261130000100_in_store_stripe_pix_loyalty.sql` permanece no histórico do Supabase. A nova migração remove os objetos antigos que deixaram de ser usados.

## Deploy

**Importante:** `supabase/config.toml` desativa `verify_jwt` somente para `stripe-webhook`, pois a Stripe não envia JWT do Supabase. A função valida a assinatura `Stripe-Signature` com `STRIPE_WEBHOOK_SECRET`. As demais Edge Functions continuam exigindo JWT.

Aplique as migrações pendentes:

```bash
supabase db push
```

Publique as funções:

```bash
supabase functions deploy create-stripe-payment-qr
supabase functions deploy get-stripe-payment-qr
supabase functions deploy create-stripe-pix-payment
supabase functions deploy stripe-webhook
supabase functions deploy stripe-connect-onboarding
supabase functions deploy stripe-connect-status
```

## Stripe Dashboard

Mantenha a configuração Connect já iniciada e confirme que o Pix está habilitado para a conta da plataforma. O webhook continua apontando para:

`https://exnjjkmkwupkettuarjk.supabase.co/functions/v1/stripe-webhook`

Eventos utilizados:
- `payment_intent.succeeded`
- `payment_intent.payment_failed`
- `payment_intent.canceled`
- `charge.refunded`
- `charge.dispute.created`
- `charge.dispute.closed`
- `account.updated`
- `account.updated` (atualização do cadastro Connect)

Configure no Supabase Secrets, caso ainda não estejam configurados:
- `STRIPE_SECRET_KEY`
- `STRIPE_WEBHOOK_SECRET`
- `STRIPE_CONNECT_RETURN_URL` (se usado pelo onboarding atual)
- `STRIPE_CONNECT_REFRESH_URL` (se usado pelo onboarding atual)

## Notificações

As notificações são registradas em `user_notifications` e aparecem no sino de notificações do cliente e da empresa dentro do Plim. Esta implementação não envia push notification do sistema operacional; para isso seria necessário integrar/configurar Firebase Cloud Messaging.

## Regras de segurança

- O QR Code é temporário (10 minutos) e contém um token aleatório.
- O primeiro cliente autenticado que reservar a cobrança fica vinculado a ela; outro cliente não consegue reutilizá-la.
- Valor e pontos são lidos do banco, nunca aceitos do conteúdo do QR Code.
- O backend confere a identidade autenticada, a empresa, o cadastro Connect e o Pix.
- Pontos são creditados somente pelo webhook de pagamento confirmado e o processamento do evento é idempotente.
- O split configurado mantém 97% para a empresa e 3% de application fee para o Plim, sujeito à elegibilidade e às taxas da Stripe.

## Validação necessária antes de produção

Este ZIP contém a implementação de código e migração, mas não significa que o Supabase já foi migrado, que as Edge Functions já foram publicadas ou que a Stripe já aprovou/ativou Pix e Connect na conta. Faça um teste completo em modo Stripe Test antes de habilitar cobranças reais.
