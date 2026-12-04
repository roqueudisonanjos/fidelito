import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

class HelpTutorialDialog {
  static Future<void> show(BuildContext context, {required bool isCompany}) {
    final steps = isCompany
        ? const [
            _HelpStep(
              Icons.qr_code_2_rounded,
              'Receba clientes',
              'Gere QR Codes temporários ou imprima um QR Code permanente. No permanente, defina os pontos por compra; o cliente escaneia o mesmo código, informa o valor da compra e paga por Pix ou cartão. Os pontos são creditados após a confirmação do pagamento. Também é possível localizar um cliente para adicionar pontos manualmente.',
            ),
            _HelpStep(
              Icons.card_giftcard_rounded,
              'Crie recompensas',
              'Cadastre descontos e brindes, definindo quantos pontos são necessários para o resgate.',
            ),
            _HelpStep(
              Icons.qr_code_scanner_rounded,
              'Valide resgates',
              'Valide pelo QR Code, digite o código da recompensa ou escolha o cliente e selecione uma recompensa pendente. Confira os dados e confirme a utilização.',
            ),
            _HelpStep(
              Icons.history_rounded,
              'Consulte o histórico',
              'Na aba Histórico da tela Validar recompensa, consulte as recompensas utilizadas e filtre os registros por nome ou WhatsApp do cliente, nome da recompensa e período de utilização. Use Limpar filtros para voltar a ver todos os registros e Atualizar para buscar os dados mais recentes.',
            ),
            _HelpStep(
              Icons.account_balance_rounded,
              'Configure sua conta bancária',
              'Na opção de recebimentos, conecte sua conta Stripe e conclua todas as etapas solicitadas. Informe seus dados pessoais ou empresariais e os dados da conta bancária de titularidade compatível. A Stripe poderá solicitar documentos para validar sua identidade e liberar os recebimentos.',
            ),
            _HelpStep(
              Icons.payments_outlined,
              'Por que preciso configurar a conta?',
              'A conexão com a Stripe é necessária para que o Plim processe os pagamentos dos clientes e repasse automaticamente à sua empresa a parte correspondente das vendas. Enquanto a conta não estiver habilitada para receber transferências, os pagamentos não poderão ser concluídos.',
            ),
            _HelpStep(
              Icons.percent_rounded,
              'Entenda a comissão do Plim',
              'No Pix, a comissão do Plim é de 2%: em uma venda de R\$ 100,00, R\$ 2,00 ficam com o Plim e R\$ 98,00 são destinados à empresa. No cartão, a comissão é de 7% + R\$ 0,39 por transação: em uma venda de R\$ 100,00, a comissão total é de R\$ 7,39 e a empresa recebe R\$ 92,61. A taxa do cartão ajuda a cobrir os custos de processamento cobrados pela Stripe. O desconto é calculado e aplicado automaticamente.',
            ),
            _HelpStep(
              Icons.insights_rounded,
              'Acompanhe resultados',
              'Consulte o dashboard e os relatórios para acompanhar clientes, pontos e recompensas.',
            ),
            _HelpStep(
              Icons.person_outline_rounded,
              'Mantenha seus dados atualizados',
              'Acesse Dados cadastrais para editar as informações da empresa e atualizar a senha da conta.',
            ),
          ]
        : const [
            _HelpStep(
              Icons.explore_outlined,
              'Encontre empresas',
              'Explore empresas disponíveis e conheça os programas de fidelidade.',
            ),
            _HelpStep(
              Icons.loyalty_rounded,
              'Participe de programas',
              'Entre nos programas que desejar. Cada empresa tem seu próprio saldo de pontos.',
            ),
            _HelpStep(
              Icons.qr_code_scanner_rounded,
              'Acumule pontos',
              'Na loja, escaneie o QR Code permanente, informe o valor da compra e escolha Pix ou cartão. Após a confirmação do pagamento, você recebe a quantidade de pontos indicada na impressão. O mesmo QR Code pode ser utilizado sem limite de vezes por qualquer cliente.',
            ),
            _HelpStep(
              Icons.card_giftcard_rounded,
              'Resgate recompensas',
              'Use seus pontos para resgatar descontos e brindes. Suas recompensas resgatadas ficam disponíveis em Minhas recompensas.',
            ),
            _HelpStep(
              Icons.qr_code_2_rounded,
              'Faça um pagamento pelo Plim',
              'Quando a empresa apresentar uma cobrança em QR Code, escaneie o código pelo aplicativo e confira o nome da empresa e o valor antes de continuar. Escolha uma das formas de pagamento disponíveis: Pix ou cartão, quando habilitado.',
            ),
            _HelpStep(
              Icons.account_balance_wallet_rounded,
              'Pague com Pix ou cartão',
              'No Pix, use o QR Code ou o código copia e cola exibido na tela e conclua o pagamento no aplicativo do seu banco dentro do prazo indicado. Se escolher cartão, siga as instruções da tela segura da Stripe para confirmar. No primeiro pagamento, você pode marcar Salvar cartão para próximos pagamentos; assim, a Stripe poderá disponibilizá-lo nas próximas compras sem que o Plim armazene o número completo ou o código de segurança. Aguarde a confirmação no Plim e evite realizar outro pagamento enquanto o primeiro estiver sendo processado.',
            ),
            _HelpStep(
              Icons.receipt_long_rounded,
              'Consulte seus pagamentos',
              'Depois da confirmação, o pagamento ficará disponível na área de pagamentos do aplicativo. Lá você pode consultar os detalhes e o status da transação. Se tiver algum problema, confira primeiro se o pagamento foi aprovado antes de tentar novamente.',
            ),
            _HelpStep(
              Icons.person_outline_rounded,
              'Gerencie sua conta',
              'Em Dados cadastrais, atualize suas informações e sua senha. Você também pode sair de um programa quando quiser.',
            ),
          ];

    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
        contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
        title: Row(
          children: [
            const Icon(Icons.help_outline_rounded, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isCompany ? 'Como usar o Plim' : 'Como funciona o Plim',
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var index = 0; index < steps.length; index++) ...[
                  _HelpStepTile(number: index + 1, step: steps[index]),
                  if (index != steps.length - 1) const Divider(height: 18),
                ],
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
  }
}

class _HelpStep {
  const _HelpStep(this.icon, this.title, this.description);
  final IconData icon;
  final String title;
  final String description;
}

class _HelpStepTile extends StatelessWidget {
  const _HelpStepTile({required this.number, required this.step});
  final int number;
  final _HelpStep step;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      CircleAvatar(
        radius: 21,
        backgroundColor: AppColors.primaryLight,
        child: Icon(step.icon, color: AppColors.primary, size: 21),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${number.toString()}. ${step.title}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              step.description,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(height: 1.4),
            ),
          ],
        ),
      ),
    ],
  );
}
