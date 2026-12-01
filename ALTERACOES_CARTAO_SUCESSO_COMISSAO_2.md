# Alterações: cartão, confirmação e comissão de 2%

## O que foi implementado
- A cobrança QR da empresa permite Pix ou cartão de crédito.
- Cartão usa Stripe PaymentSheet; os dados do cartão são coletados pelo SDK Stripe.
- A cobrança continua usando Destination Charges: 98% para a empresa e 2% de application fee para o Plim (antes das tarifas Stripe).
- Depois do pagamento, o app consulta o registro `payments` e apresenta a tela de sucesso somente quando o status passa a `paid`.
- Ao retornar ao app do banco, a tela tenta consultar o status; também há o botão **Já paguei, verificar**.
- O webhook existente continua sendo a fonte de confirmação e de crédito dos pontos. O retorno ao app não credita pontos por conta própria.

## Configuração necessária para cartão
1. Configure a chave publicável da Stripe no build do Flutter. Não use chave secreta no aplicativo:
   - `STRIPE_PUBLISHABLE_KEY=pk_test_...` para testes.
   - `STRIPE_PUBLISHABLE_KEY=pk_live_...` somente após validar em produção.
2. A chave é passada via `--dart-define`:
   ```bash
   flutter run --dart-define=SUPABASE_URL=https://SEU_PROJETO.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=SUA_CHAVE_SUPABASE --dart-define=STRIPE_PUBLISHABLE_KEY=pk_test_SUA_CHAVE
   ```
   Preserve os demais `--dart-define` que seu projeto já utiliza.
3. Confirme que `card` está habilitado na conta Stripe da plataforma e que a conta conectada da empresa está apta a receber transferências.
4. Publique a Edge Function atualizada:
   ```bash
   supabase functions deploy create-stripe-pix-payment
   supabase functions deploy stripe-webhook
   ```
5. Mantenha o endpoint webhook inscrito em `payment_intent.succeeded`, `payment_intent.payment_failed`, `payment_intent.canceled`, além dos eventos de reembolso já configurados.

## Testes recomendados
- Use chave `pk_test_` e secret de teste da Stripe, com conta conectada de teste.
- Teste Pix: gerar QR, pagar em ambiente de teste e retornar ao app; deve aparecer sucesso só após webhook.
- Teste cartão aprovado e recusado; confirme que pontos só são creditados após webhook.
- Teste cancelamento da PaymentSheet.
- Antes de produção, valide as permissões da chave restrita Stripe para PaymentIntents e Transfers.
- Não compartilhe chaves secretas. `STRIPE_PUBLISHABLE_KEY` é publicável; `STRIPE_SECRET_KEY` fica apenas nos Supabase Secrets.

## Observações
- A tela de sucesso verifica `payments.status = paid`. A Edge Function do webhook precisa estar implantada e recebendo eventos para essa confirmação acontecer.
- A interface atual usa o fluxo de QR de pagamento no estabelecimento; não foi adicionado parcelamento.
- A comissão é calculada em centavos com arredondamento para o centavo mais próximo. Registros antigos permanecem com os valores históricos; reembolsos usam os valores efetivamente gravados em cada pagamento.
