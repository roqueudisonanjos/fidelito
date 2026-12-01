# Solicitação de reembolso pelo cliente

## O que foi implementado

- Filtro por data inicial e final no histórico de pagamentos do cliente.
- Cliente pode solicitar reembolso de pagamentos confirmados pela Stripe, informando o motivo.
- A solicitação fica registrada no pagamento e impede solicitações simultâneas.
- A empresa recebe uma notificação no app e, ao tocar nela, é direcionada para Pagamentos recebidos.
- A empresa visualiza o motivo e pode aprovar ou recusar a solicitação.
- A aprovação processa o reembolso integral na Stripe, revertendo transferência e comissão quando aplicável.
- A recusa registra o motivo opcional e envia uma notificação ao cliente.
- Cliente acompanha solicitação em análise, reembolso aprovado/em processamento ou recusa no histórico.

## Arquivos principais

- `lib/pages/payments/payment_history_page.dart`
- `lib/services/payment_service.dart`
- `lib/pages/customer/notifications_page.dart`
- `supabase/functions/create-stripe-refund/index.ts`
- `supabase/migrations/20261201000400_customer_refund_requests.sql`

## Publicação necessária no Supabase

1. Aplicar a migration `20261201000400_customer_refund_requests.sql`.
2. Publicar novamente a Edge Function `create-stripe-refund`.
3. Manter configurado o secret `STRIPE_SECRET_KEY` no Supabase.

A aprovação somente é considerada concluída pela aplicação após a Stripe aceitar o reembolso. O webhook existente continua responsável por atualizar o pagamento para reembolsado e estornar pontos quando aplicável.
