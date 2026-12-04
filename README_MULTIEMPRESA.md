# Atualização multiempresa do Vanty

Esta entrega adiciona a descoberta de empresas por cidade, adesão a programas de fidelidade e consulta individual de saldo, benefícios e histórico por empresa.

Leia `MIGRACAO_E_TESTES.md` antes de implantar. O SQL está em `supabase/migrations/20261113000100_multi_company_loyalty.sql`.

**Importante:** a migração SQL ainda precisa ser executada manualmente no Supabase, primeiro em ambiente de teste. Nenhuma alteração foi aplicada ao banco de produção. O diretório `build/`, arquivos locais de configuração e o diretório temporário `supabase/.temp/` foram excluídos do ZIP para evitar artefatos grandes e dados de vinculação local; os arquivos de código e configuração do projeto foram preservados.


## Atualização adicional (14/11/2026)

- Menu inferior do cliente com ícones e botão central de QR Code.
- Removido o cartão de total de pontos da tela inicial.
- Cidade/UF no perfil do cliente, com preenchimento manual ou pela localização do dispositivo.
- Explorar usa a cidade/UF do perfil ou tenta obter a localização com permissão; também mostra promoções ativas.
- Empresa pode adicionar pontos manualmente na tela Meus clientes.
- Execute também `20261114000100_profile_location_and_manual_points.sql` no Supabase.

## Atualização adicional (01/12/2026)

- Pagamento com cartão desativado por enquanto na tela de pagamento do cliente. A condição central está em `AppConfig.cardPaymentsEnabled` (`false`); quando o fluxo nativo Android/iOS estiver pronto e validado, basta habilitar a flag.
- A empresa pode adicionar pontos manualmente diretamente no detalhe de cada cliente, em **Meus clientes**. A operação utiliza a função segura `award_customer_points`, que atualiza o saldo e registra a transação no histórico. A função está definida na migração `20261114000100_profile_location_and_manual_points.sql`; execute-a no Supabase caso ainda não tenha sido aplicada.

## Pagamentos por Pix e cartão (Stripe)

- Pix: comissão do Plim de 2% sobre a cobrança.
- Cartão: comissão do Plim de 7% + R$ 0,39 por cobrança. O valor é calculado no backend e descontado da parte destinada à empresa via `application_fee_amount`.
- Cartão salvo: o cliente precisa marcar explicitamente a opção de salvar. O Plim cria/vincula um Customer da Stripe e usa `setup_future_usage=off_session`; PaymentSheet recebe o Customer e uma chave efêmera para apresentar cartões salvos em compras futuras. O Plim armazena apenas o ID do Customer, nunca PAN ou CVC.

Para publicar a funcionalidade:
1. Execute a migration `20261201000500_stripe_saved_cards.sql` no Supabase.
2. Publique novamente a Edge Function `create-stripe-pix-payment`.
3. Compile o aplicativo com `STRIPE_PUBLISHABLE_KEY` e mantenha `STRIPE_SECRET_KEY` configurada nos Supabase Secrets.
4. Configure o webhook Stripe para receber `payment_intent.succeeded`, `payment_intent.payment_failed` e `payment_intent.canceled`.

A opção de cartão fica habilitada em `AppConfig.cardPaymentsEnabled`. A Stripe PaymentSheet requer execução em plataforma compatível e a chave pública configurada.
