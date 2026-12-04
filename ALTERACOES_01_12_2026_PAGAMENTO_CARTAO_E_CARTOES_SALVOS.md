# Pagamento com cartão e cartão salvo

## Regras comerciais
- Pix: comissão Plim de 2%.
- Cartão: comissão Plim de 7% + R$ 0,39 por transação.
- O backend calcula a comissão e envia o valor como `application_fee_amount` na cobrança Stripe Connect (destination charge).

## Fluxo do cliente
- A tela de cobrança por QR Code permite escolher Pix ou cartão.
- Ao escolher cartão, o cliente pode marcar explicitamente “Salvar cartão para próximos pagamentos”.
- O PaymentIntent é criado com `setup_future_usage=off_session` somente quando o cliente opta por salvar.
- Para clientes com cartão previamente salvo, a PaymentSheet recebe `customerId` e `customerEphemeralKeySecret`, permitindo reutilizar o método de pagamento.
- O Plim armazena somente o identificador do Customer Stripe; os dados do cartão ficam sob custódia da Stripe.

## Arquivos alterados
- `lib/core/config/app_config.dart`
- `lib/pages/customer/payment_qr_checkout_page.dart`
- `lib/services/payment_service.dart`
- `lib/widgets/help_tutorial_dialog.dart`
- `supabase/functions/create-stripe-pix-payment/index.ts`
- `supabase/migrations/20261201000500_stripe_saved_cards.sql`

## Publicação
1. Executar a migration `20261201000500_stripe_saved_cards.sql`.
2. Republicar `create-stripe-pix-payment`.
3. Conferir `STRIPE_SECRET_KEY` no Supabase e `STRIPE_PUBLISHABLE_KEY` na compilação Flutter.
4. Testar em modo de teste da Stripe: primeiro pagamento com salvamento marcado, pagamento seguinte reutilizando cartão, cancelamento, falha e reembolso.
