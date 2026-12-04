# Correção do analyze e cartão temporariamente desativado

- Mantida a página `static_qr_payment_amount_page.dart` do fluxo de QR Code permanente.
- Garantido em `PaymentService` o método `createStaticQrPaymentSession`, que chama a Edge Function `create-stripe-payment-qr` com `static_qr_code` e `amount_cents`.
- Removido o import redundante `dart:typed_data` de `qr_print_service.dart`; `Uint8List` continua disponível por `package:flutter/services.dart`.
- Mantido o pagamento por cartão temporariamente desativado no app (`AppConfig.cardPaymentsEnabled = false`) e bloqueado também na Edge Function `create-stripe-pix-payment`.
- Pix e QR Code permanente continuam disponíveis; o QR temporário também é preservado.
