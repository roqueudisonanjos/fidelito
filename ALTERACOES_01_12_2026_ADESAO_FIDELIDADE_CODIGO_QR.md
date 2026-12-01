# Alterações — adesão à fidelidade e código de pagamento por texto

## Regra de adesão no pagamento presencial

- Ao abrir uma cobrança QR, a função `get-stripe-payment-qr` consulta se o cliente possui uma adesão ativa (`loyalty_accounts.left_at IS NULL`) para aquela empresa.
- Clientes já fidelizados seguem com a pontuação configurada.
- Clientes não fidelizados recebem a escolha **Aderir e pagar** ou **Só pagar**.
- A escolha é enviada à função de pagamento e validada novamente no servidor. O cliente que escolhe apenas pagar tem `points_reward = 0` e `loyalty_opt_in = false`.
- A adesão só é criada/reativada depois que a Stripe confirma o pagamento pelo webhook. O cliente que só paga não recebe pontos e não ganha adesão.
- Clientes que saíram anteriormente do programa e escolhem aderir são reativados após o pagamento confirmado.

## Código QR por mensagem

- A tela da empresa mostra o conteúdo do QR Code e o botão **Copiar código para enviar**.
- Na tela de leitura do cliente, foi incluída a opção **Inserir código recebido por mensagem**. O cliente cola o código recebido e abre a mesma tela de pagamento.

## Aplicação

Execute no projeto:

```bash
supabase db push
supabase functions deploy get-stripe-payment-qr
supabase functions deploy create-stripe-pix-payment
flutter pub get
flutter analyze
```

O webhook `stripe-webhook` não precisa ser redeployado por esta mudança; a migration atualiza a função SQL chamada pelo webhook.

Teste primeiro com pagamentos de teste da Stripe: cliente já fidelizado, cliente novo que adere, cliente novo que escolhe só pagar, e cliente que havia saído do programa e volta a aderir.
