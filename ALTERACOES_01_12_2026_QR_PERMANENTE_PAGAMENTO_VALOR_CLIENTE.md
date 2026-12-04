# QR Code permanente com pagamento por valor informado pelo cliente

## Funcionamento
- A empresa define os pontos concedidos por compra ao gerar/atualizar seu QR Code permanente.
- O mesmo código permanente é mantido e pode ser escaneado sem limite de clientes ou de utilizações.
- A impressão inclui o nome/logo do Plim, nome/logo da empresa, QR Code e a quantidade de pontos.
- O QR impresso usa o identificador `plim-static-pay:` para abrir o novo fluxo de pagamento.
- O cliente informa o valor da compra antes de visualizar as formas de pagamento.
- O backend valida o QR permanente e cria uma sessão individual de pagamento com o valor informado e os pontos definidos pela empresa.
- Cada sessão individual é de uso único, mas o QR permanente não é consumido nem desativado. Cada novo escaneamento cria uma nova sessão.
- O cliente pode escolher Pix ou cartão na tela de checkout já existente.
- Os pontos são creditados após a confirmação do pagamento pela Stripe. Para esse fluxo, a adesão aos pontos é considerada confirmada, já que o QR foi divulgado como uma compra com pontuação.

## Arquivos principais
- `lib/pages/customer/static_qr_payment_amount_page.dart`
- `lib/pages/customer/qr_scanner_page.dart`
- `lib/pages/company/printable_static_qr_page.dart`
- `lib/services/payment_service.dart`
- `lib/services/qr_print_service.dart`
- `lib/core/router/app_router.dart`
- `supabase/functions/create-stripe-payment-qr/index.ts`
- `supabase/functions/get-stripe-payment-qr/index.ts`
- `supabase/migrations/20261201000700_static_qr_payment_amount.sql`

## Publicação
1. Aplicar a migration `20261201000700_static_qr_payment_amount.sql` no Supabase.
2. Fazer deploy das Edge Functions:
   - `supabase functions deploy create-stripe-payment-qr`
   - `supabase functions deploy get-stripe-payment-qr`
3. Atualizar o aplicativo Flutter.
4. Imprimir novamente o QR Code permanente para que ele passe a usar o prefixo de pagamento. Os impressos antigos continuam com o comportamento antigo e devem ser substituídos para usar o novo fluxo.

O QR temporário de pagamento permanece com seu fluxo original.
