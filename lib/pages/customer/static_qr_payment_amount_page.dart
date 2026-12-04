import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/payment_service.dart';

class StaticQrPaymentAmountPage extends StatefulWidget {
  const StaticQrPaymentAmountPage({super.key, required this.code});
  final String code;

  @override
  State<StaticQrPaymentAmountPage> createState() => _StaticQrPaymentAmountPageState();
}

class _StaticQrPaymentAmountPageState extends State<StaticQrPaymentAmountPage> {
  final _service = PaymentService();
  final _amountController = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final raw = _amountController.text.trim();
    final normalized = raw.contains(',')
        ? raw.replaceAll('.', '').replaceAll(',', '.')
        : raw;
    final amount = double.tryParse(normalized);
    if (amount == null || amount < 1 || amount > 999999) {
      setState(() => _error = 'Informe um valor entre R\$ 1,00 e R\$ 999.999,00.');
      return;
    }

    setState(() { _loading = true; _error = null; });
    try {
      final session = await _service.createStaticQrPaymentSession(
        code: widget.code,
        amountCents: (amount * 100).round(),
      );
      if (!mounted) return;
      await context.push('/customer/pay/${session['token']}');
      if (!mounted) return;
      context.pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Valor da compra')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.receipt_long_rounded, size: 64),
                const SizedBox(height: 18),
                Text('Quanto você vai pagar?', textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('Informe o valor total da compra. Depois você poderá escolher entre Pix e cartão. Os pontos indicados no QR Code serão creditados após a confirmação do pagamento.', textAlign: TextAlign.center),
                const SizedBox(height: 24),
                TextField(
                  controller: _amountController,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Valor a pagar',
                    prefixText: 'R\$ ',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.payments_outlined),
                  ),
                  onSubmitted: (_) => _loading ? null : _continue(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, textAlign: TextAlign.center,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _loading ? null : _continue,
                  icon: _loading
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.arrow_forward_rounded),
                  label: Text(_loading ? 'Verificando...' : 'Continuar para pagamento'),
                ),
                const SizedBox(height: 8),
                Text('O valor será exibido antes de você confirmar o pagamento.', textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
