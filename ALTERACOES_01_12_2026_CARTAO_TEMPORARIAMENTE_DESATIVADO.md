# Alteração — pagamento com cartão temporariamente desativado

- A opção Cartão foi ocultada na tela de checkout do cliente.
- O Pix permanece disponível como forma de pagamento.
- O backend também rejeita novas tentativas com `payment_method=card`, evitando que a opção seja contornada por chamadas diretas à Edge Function.
- A implementação de cartão, incluindo cartões salvos e PaymentSheet, foi preservada no código para uma reativação futura.

## Publicação

1. Atualize/republique o aplicativo Flutter.
2. Publique a Edge Function atualizada: `supabase functions deploy create-stripe-pix-payment`.

Para reativar futuramente, altere `AppConfig.cardPaymentsEnabled` para `true` e remova o bloqueio temporário de cartão na Edge Function.
