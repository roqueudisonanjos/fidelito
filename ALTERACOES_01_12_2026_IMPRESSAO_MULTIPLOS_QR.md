# Alterações — impressão de múltiplos QR Codes

- A tela de impressão permite configurar de 1 a 4 QR Codes por vez.
- Cada QR Code recebe uma quantidade de pontos própria; valores repetidos são bloqueados.
- Os códigos são criados de forma independente, mantendo válidos os QR Codes impressos anteriormente.
- A impressão gera uma única página A4 com os códigos organizados em grade 2 × 2.
- A arte impressa não contém a frase “QR Code permanente” nem menciona pagamento com cartão.
- A instrução impressa orienta o cliente a escanear, informar o valor da compra e concluir o pagamento pelo aplicativo.

## Banco de dados

Aplicar a migration `supabase/migrations/20261201000800_multiple_static_qr_codes_print.sql` no projeto Supabase antes de utilizar a nova geração. Ela cria a função `create_static_qr_code_for_print`, que gera um novo código independente sem alterar o QR Code estático já existente da empresa.
