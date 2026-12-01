# Atualização da Gestão e reembolsos — 30/11/2026

## Área empresarial
- Removido da Home o atalho de solicitações de pontos por QR permanente.
- Removida a ação de adicionar pontos manualmente na lista/detalhe de clientes.
- A função `award_customer_points` deixa de estar acessível ao papel `authenticated`.
- QR permanente antigo deixa de gerar novas solicitações de pontos; a leitura informa que a empresa deve gerar um QR de pagamento no Plim. QR temporário legado permanece inalterado.
- Home empresarial passa a mostrar clientes fidelizados e valor líquido recebido pela empresa nos últimos sete dias.
- Gestão ganhou dois cards de navegação maiores para Dashboard e Meus clientes.
- Dashboard ganhou filtro de período e indicadores de clientes, novos clientes fidelizados, recebimento líquido da empresa, pagamentos, reembolsos, ticket médio, pontos, transações e recompensas.

## Reembolsos
- A área de pagamentos recebidos mostra a ação Reembolsar em pagamentos Stripe confirmados.
- Nesta primeira versão, o reembolso é integral. O backend valida a sessão, confirma que o pagamento pertence à empresa autenticada e impede solicitações simultâneas/duplicadas.
- A Stripe recebe `reverse_transfer=true` e `refund_application_fee=true` para devolver ao cliente e reverter a transferência e a comissão de aplicação do Plim.
- O webhook atualiza o estado do reembolso e o fluxo SQL existente estorna os pontos em reembolsos integrais.
- A Stripe pode recusar a reversão se os fundos não estiverem disponíveis no saldo da conta conectada; o endpoint devolve o erro sem marcar o pagamento como reembolsado.

## Migration e Edge Function
- `supabase/migrations/20261130000300_company_dashboard_refunds.sql`
- `supabase/functions/create-stripe-refund/index.ts`

## Observações de implantação
- Aplicar a migration antes de publicar o app, pois o app passa a consultar `joined_at`, `refund_status` e `refunded_amount_cents`.
- Publicar `create-stripe-refund` e atualizar `stripe-webhook`.
- A chave restrita `rk_live_` precisa ter permissões de escrita para Refunds, Transfers (para reversões) e Application Fees (para devolver a comissão), além das permissões Connect já usadas no onboarding. Conceder somente o necessário e validar no modo de produção com cautela.
- Não foi possível executar `flutter analyze`, `deno check` ou aplicar a migration neste ambiente: Flutter/Dart, Deno e Supabase CLI não estão instalados. Fazer esses testes no ambiente do projeto antes de liberar a versão.
