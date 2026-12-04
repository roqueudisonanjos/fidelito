# QR Code permanente para impressão

- Adicionada à área da empresa a opção **QR Code permanente para imprimir**, sem remover o fluxo existente de QR Code temporário para cobrança.
- A empresa informa a quantidade de pontos por cliente e gera/carrega seu QR permanente.
- O código permanente ativo é reutilizado nas próximas visitas à tela, preservando o QR já impresso.
- A impressão gera PDF em A5 com marca Plim, nome e logo da empresa, QR Code e quantidade de pontos.
- O QR permanente não expira, pode ser utilizado por vários clientes e cada cliente pode utilizá-lo uma vez. O resgate credita os pontos diretamente na conta do cliente.
- O QR temporário continua com validade e uso único global; o fluxo existente de cobrança temporária não foi removido nem alterado.

## Publicação

Aplicar a migration `20261201000600_reuse_company_static_qr.sql` no Supabase. Não é necessário alterar a Edge Function de pagamento.
