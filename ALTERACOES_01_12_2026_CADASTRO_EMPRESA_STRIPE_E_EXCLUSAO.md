# Ajustes — cadastro, exclusão e Stripe

## Exclusão de conta empresarial
- A empresa pode iniciar a exclusão mesmo quando está ativa.
- O encerramento continua exigindo confirmação da senha.
- A rotina de exclusão encerra o programa, notifica os clientes vinculados, desativa a empresa e remove o acesso do responsável.

## Cadastro empresarial
- A mensagem de conclusão informa que a empresa já está ativa e pode utilizar o Plim.
- A etapa de aprovação manual foi removida do fluxo de criação.
- Ao concluir o cadastro, a empresa recebe a opção de configurar imediatamente a conta bancária pela Stripe ou fazer isso depois.
- A função legada de criação de empresa (seis parâmetros) também passa a ativar a empresa automaticamente, por meio da migração `20261201000200_company_signup_automatic_activation.sql`.

## Stripe
- O cartão de conexão/atualização da Stripe aparece somente na seção Gestão.
- O cartão foi removido do Dashboard.
- A opção fica fora das telas Dashboard e Meus Clientes.

## Implantação
- Aplicar as migrações SQL pendentes no Supabase.
- Publicar novamente a Edge Function `account-management` caso o ambiente ainda esteja usando a versão anterior.
- Fazer `flutter pub get` e executar `flutter analyze` no ambiente de desenvolvimento antes de publicar o aplicativo.
