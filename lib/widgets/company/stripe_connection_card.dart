import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/payment_service.dart';

/// Atalho compartilhado para conectar ou atualizar a conta Stripe da empresa.
class StripeConnectionCard extends StatefulWidget {
  /// Oculta o card quando a conta Stripe já está ativa e apta a receber.
  final bool hideWhenConnected;

  const StripeConnectionCard({super.key, this.hideWhenConnected = false});

  @override
  State<StripeConnectionCard> createState() => _StripeConnectionCardState();
}

class _StripeConnectionCardState extends State<StripeConnectionCard> {
  final PaymentService _paymentService = PaymentService();
  Map<String, dynamic>? _connection;
  bool _loading = true;
  bool _connecting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    try {
      final status = await _paymentService.getStripeConnectionStatus();
      if (!mounted) return;
      setState(() {
        _connection = status;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _connect() async {
    setState(() => _connecting = true);
    try {
      final link = await _paymentService.createStripeOnboardingLink();
      final uri = Uri.parse(link);
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('Não foi possível abrir a configuração da Stripe.');
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Na home, não exibe o card durante a consulta nem depois que a conta
    // estiver ativa. Em caso de erro, mantém o card visível para permitir
    // que a empresa confira novamente o status.
    if (widget.hideWhenConnected && _loading) {
      return const SizedBox.shrink();
    }

    final connected = _connection?['stripe_account_status'] == 'active' &&
        _connection?['transfers_enabled'] == true;

    if (widget.hideWhenConnected && connected) {
      return const SizedBox.shrink();
    }
    final hasAccount = (_connection?['stripe_account_id']?.toString() ?? '').isNotEmpty;
    final status = connected
        ? 'Conta conectada e apta a receber pagamentos e habilitar a concessão manual de pontos.'
        : hasAccount
            ? 'Conclua ou atualize seu cadastro bancário na Stripe. Enquanto isso, sua empresa não poderá receber pagamentos nem conceder pontos manualmente.'
            : 'Configure sua conta bancária na Stripe. Ela é necessária para receber pagamentos e conceder pontos manualmente aos clientes.';

    final warningColor = Theme.of(context).colorScheme.error;
    return Card(
      color: connected ? null : warningColor.withValues(alpha: .06),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: connected ? Theme.of(context).colorScheme.outlineVariant : warningColor.withValues(alpha: .45)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.account_balance_wallet_outlined, size: 27, color: connected ? Colors.green : warningColor),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Conta bancária e recebimentos',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              if (connected) const Icon(Icons.check_circle, color: Colors.green),
            ]),
            const SizedBox(height: 8),
            Text(
              _loading ? 'Verificando sua conexão...' : (_error ?? status),
              style: TextStyle(color: connected ? Theme.of(context).colorScheme.onSurfaceVariant : warningColor, fontWeight: connected ? FontWeight.normal : FontWeight.w600),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _loading || _connecting ? null : _connect,
                icon: _connecting
                    ? const SizedBox(width: 18, height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.open_in_new),
                label: Text(_connecting
                    ? 'Abrindo Stripe...'
                    : connected
                        ? 'Atualizar conta Stripe'
                        : hasAccount
                            ? 'Continuar configuração'
                            : 'Configurar conta bancária'),
              ),
            ),
            if (!connected)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: _loadStatus, child: const Text('Verificar status')),
              ),
            const SizedBox(height: 4),
            const Text(
              'Sem a conta Stripe concluída, os pagamentos ficam indisponíveis e a empresa não pode adicionar pontos manualmente aos clientes.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => context.push('/company/payments'),
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Ver pagamentos recebidos'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
