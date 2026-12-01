# Prazo para solicitação de reembolso

- O cliente pode solicitar reembolso em até 7 dias corridos após a confirmação do pagamento (`paid_at`).
- O prazo é calculado a partir de `paid_at`, não de `created_at` nem da visualização do pagamento.
- A tela do cliente exibe a data e hora limite e só apresenta o botão enquanto o prazo estiver aberto. Após o prazo, informa que ele terminou.
- A Edge Function `create-stripe-refund` valida novamente o prazo no servidor antes de registrar a solicitação. Pagamentos sem `paid_at` válido são recusados por segurança.
- A regra não altera solicitações já registradas dentro do prazo nem o fluxo de análise/aprovação da empresa.

## Publicação

Republicar a Edge Function `create-stripe-refund` no Supabase. Não é necessária uma nova migration para esta alteração.
