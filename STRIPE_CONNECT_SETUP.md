# Configuração dos pagamentos presenciais do Plim com Stripe Connect

Esta versão usa Stripe Connect com Destination Charges e um único QR Code por cobrança. A empresa informa valor e pontos e gera um QR Code temporário; o cliente escaneia esse código pelo leitor dentro do Plim, confere os dados e inicia o pagamento. O backend associa a cobrança ao cliente autenticado, cria um PaymentIntent Pix na conta da plataforma, direciona 98% à conta conectada e retém 2% como application fee. As tarifas de processamento do pagamento são debitadas da plataforma, conforme as regras Stripe aplicáveis ao Destination Charge.

## 1. Pré-requisitos na Stripe

1. Use uma conta Stripe brasileira pertencente ao Plim e conclua a ativação do Stripe Connect.
2. No Dashboard, configure o perfil da plataforma e o onboarding das contas conectadas.
3. Abra **Configurações → Formas de pagamento** (Settings → Payment methods), procure **Pix** e ative-o se a opção estiver disponível para a conta Plim.
4. A disponibilidade de Pix para empresas brasileiras pode exigir elegibilidade/habilitação pela Stripe. Se Pix não aparecer no Dashboard, solicite habilitação ao suporte/comercial Stripe antes de testar o fluxo.
5. Comece com chaves de teste (`sk_test_...`). Só use chaves de produção após concluir credenciamento e validação.

A Stripe confirma que, após criar um PaymentIntent com Pix, gera QR Code/código Pix e envia confirmação quando o cliente paga. Para contas brasileiras, Pix é pagamento único em BRL. Consulte: https://support.stripe.com/questions/how-to-enable-pix-as-a-payment-method-in-brazil?locale=pt-BR

Na criação das contas conectadas (Accounts v2), o backend define `defaults.responsibilities.fees_collector = application` e `defaults.responsibilities.losses_collector = application`. Assim, a plataforma Plim assume a cobrança das tarifas aplicáveis e a responsabilidade por perdas/saldos negativos associados às contas conectadas, conforme o modelo de marketplace. Considere esse risco operacional e contratual antes de produção.

## 2. Segredos do Supabase

Em **Supabase → Project Settings → Edge Functions → Secrets**, configure:

- `STRIPE_SECRET_KEY`: chave secreta da conta Stripe do Plim (`sk_test_...` ou `rk_live_...`).
- `STRIPE_WEBHOOK_SECRET`: Signing secret do webhook (`whsec_...`).
- `STRIPE_CONNECT_RETURN_URL` (opcional): retorno do onboarding. Padrão: `https://plim.web.app/#/company?stripe_connect=return`.
- `STRIPE_CONNECT_REFRESH_URL` (opcional): renovação do link. Padrão: `https://plim.web.app/#/company?stripe_connect=refresh`.

Nunca coloque chave secreta Stripe no Flutter, Firebase Hosting ou repositório.

## 3. Criar webhook no Dashboard da Stripe

1. Ative o modo de teste no Dashboard para configurar o endpoint de teste.
2. Abra **Developers → Webhooks** (em algumas versões da interface, Workbench → Webhooks) e clique em **Add destination / Add endpoint**.
3. Selecione eventos originados **na conta da plataforma Plim**. Os PaymentIntents de Destination Charges são criados na conta da plataforma; não selecione somente eventos de contas conectadas.
4. Informe a URL:

   `https://exnjjkmkwupkettuarjk.supabase.co/functions/v1/stripe-webhook`

5. Selecione estes eventos:
   - `payment_intent.succeeded`
   - `payment_intent.payment_failed`
   - `payment_intent.canceled`
   - `charge.refunded`
   - `charge.dispute.created`
   - `charge.dispute.closed`
   - `account.updated` (atualização da conta conectada)
6. Salve o endpoint, abra seus detalhes e copie o **Signing secret** que começa com `whsec_`.
7. Cadastre esse valor como `STRIPE_WEBHOOK_SECRET` nos Secrets do Supabase.
8. Repita a configuração no modo live somente quando for publicar em produção. O endpoint de teste e o endpoint live possuem Signing secrets diferentes.

O webhook valida a assinatura `Stripe-Signature` antes de processar os eventos. O código também trata `account.updated` quando esse evento estiver configurado no endpoint.

## 4. Migrações deste fluxo

Execute `supabase db push`. A sequência relevante é:

- `20261129000100_pagarme_marketplace_payments.sql` — migração-base histórica que criou a estrutura genérica `payments`, `company_payment_accounts` e `payment_webhook_events`. O nome Pagar.me permaneceu por histórico; ela não significa que o Pagar.me continue ativo.
- `20261129000200_stripe_connect_payments.sql` — configura Stripe Connect e cria `process_stripe_payment_event`, que credita pontos uma única vez após a confirmação e trata estornos/contestações.
- `20261130000100_in_store_stripe_pix_loyalty.sql` — migração intermediária histórica do fluxo anterior; adiciona `payments.source_type`.
- `20261130000200_single_payment_qr_flow.sql` — cria `payment_qr_sessions`, funções seguras para reservar uma cobrança para um único cliente e atualizar seu estado, remove a antiga tabela de QR de identificação do cliente e atualiza o processamento do webhook para criar notificações para cliente e empresa.

Aplique as migrações em ordem. Se as anteriores já foram aplicadas, `supabase db push` aplicará somente a nova migração pendente.

## 5. Publicar Edge Functions

**Atenção ao webhook:** o `supabase/config.toml` contém `[functions.stripe-webhook] verify_jwt = false`. Isso é obrigatório porque a Stripe não envia JWT do Supabase; a função valida a assinatura `Stripe-Signature` usando `STRIPE_WEBHOOK_SECRET`. As outras funções permanecem protegidas por JWT.


```bash
supabase functions deploy stripe-connect-onboarding
supabase functions deploy stripe-connect-status
supabase functions deploy create-stripe-payment-qr
supabase functions deploy get-stripe-payment-qr
supabase functions deploy create-stripe-pix-payment
supabase functions deploy stripe-webhook
```

## 6. Como o fluxo funciona no aplicativo

1. A empresa conecta sua conta Stripe pelo Dashboard do Plim.
2. A empresa abre **Gerar QR Code de pagamento**, informa o valor em reais e quantos pontos o cliente receberá.
3. O backend cria uma sessão de cobrança com token aleatório e validade de dez minutos. O QR Code contém somente a referência segura da cobrança; o valor e os pontos são consultados no banco, não confiados ao conteúdo do QR.
4. O cliente abre o Plim, escolhe **Escanear QR Code de pagamento ou fidelidade** e lê o código apresentado pela empresa.
5. O Plim abre a página de confirmação com nome da empresa, valor e pontos. Ao continuar, o backend associa a sessão ao ID do cliente autenticado e impede que outro cliente reutilize o QR.
6. O backend cria um PaymentIntent Pix com `application_fee_amount` de 2% e `transfer_data[destination]` da empresa. O cliente paga usando o QR Pix ou código copia e cola no aplicativo bancário.
7. O webhook `payment_intent.succeeded` confirma o pagamento e executa `process_stripe_payment_event`; essa função credita os pontos uma única vez e grava uma notificação para o cliente e outra para o responsável da empresa.

O QR de cobrança expira em dez minutos. Depois que um cliente inicia o pagamento, a cobrança fica reservada para ele; o Pix gerado tem validade de 30 minutos, conforme a configuração enviada ao PaymentIntent. O QR de cobrança deve ser escaneado pelo leitor dentro do Plim (o payload `plim-pay:` ainda não está configurado como App Link para a câmera nativa do celular).

As notificações ficam disponíveis no sino de notificações do cliente e da empresa dentro do aplicativo. Esta implementação não envia notificações push do sistema operacional; isso exigiria configurar Firebase Cloud Messaging.

## 7. Divisão financeira

Em um pagamento de R$ 100,00:
- R$ 97,00 são direcionados à conta conectada da empresa.
- R$ 3,00 são retidos pelo Plim como application fee.
- As tarifas Stripe aplicáveis ao Destination Charge são debitadas da plataforma Plim, reduzindo a receita líquida do Plim.

Confirme com a Stripe os custos de processamento e Connect aplicáveis ao contrato e à conta brasileira antes de operar em produção.

## 8. Roteiro de teste em sandbox

Antes de testar, confirme que o Supabase recebeu as migrações e que todas as seis Edge Functions foram publicadas. Configure `STRIPE_SECRET_KEY` com `sk_test_...` e `STRIPE_WEBHOOK_SECRET` com o signing secret do endpoint criado no modo de teste. Não use chaves `rk_live_...` nesta etapa.

1. Crie ou use uma conta de empresa de teste e conclua o onboarding Connect no modo de teste.
2. Confirme no painel Stripe que a conta conectada está habilitada para receber transferências.
3. Entre no Plim com uma conta de empresa e gere uma cobrança pequena, por exemplo R$ 1,00 e 10 pontos.
4. Entre em outro aparelho/sessão com uma conta de cliente e escaneie o QR Code pelo leitor do Plim.
5. Confira empresa, valor e pontos; prossiga e verifique se o Pix QR/copia e cola é apresentado.
6. Conclua o pagamento usando o cenário de teste Pix disponibilizado pela Stripe para a conta.
7. No Dashboard Stripe, confirme o PaymentIntent como `succeeded` e a entrega do evento `payment_intent.succeeded` ao webhook.
8. No Plim, confirme o pagamento no histórico, os pontos no saldo e as notificações tanto do cliente quanto da empresa.
9. Confira no Dashboard Stripe o Destination Charge, a transferência de 98% e a application fee de 2%. A taxa de processamento da Stripe pode reduzir o líquido do Plim.
10. Tente escanear novamente o mesmo QR Code: ele deve ser recusado como já utilizado.

Se o Pix não estiver disponível no modo de teste ou na conta Stripe, o fluxo não poderá ser validado até a Stripe habilitar o método. As contas brasileiras aceitam Pix em BRL e pagamentos únicos, sujeito à elegibilidade da conta.

## 9. Validação pendente

O ZIP foi alterado, mas este ambiente não possui Flutter/Dart/Deno/Supabase CLI. Ainda é necessário executar `flutter analyze`, `dart format`, `deno check`, aplicar as migrações no banco de teste e concluir uma transação Pix em modo de teste. O Pix brasileiro da Stripe pode depender de habilitação/convite; sem essa habilitação, o endpoint não conseguirá retornar QR Pix.


**Compatibilidade de capabilities:** a criação da conta conectada solicita `configuration.merchant.capabilities.card_payments` junto com `configuration.recipient.capabilities.stripe_balance.stripe_transfers`, pois a validação retornada pela Stripe para a conta/plataforma deste projeto exige ambos. As cobranças continuam sendo criadas na conta da plataforma com Destination Charges; a solicitação de `card_payments` não altera por si só o destino das cobranças. Confirme no ambiente de teste que a Stripe aceita a combinação e quais requisitos adicionais de verificação ela solicita antes de habilitar produção.
