import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter/services.dart';
import '../../services/payment_service.dart';

class GenerateQrPage extends StatefulWidget {
  const GenerateQrPage({super.key});
  @override
  State<GenerateQrPage> createState() => _GenerateQrPageState();
}

class _GenerateQrPageState extends State<GenerateQrPage> {
  final _service = PaymentService();
  final _amountController = TextEditingController();
  final _pointsController = TextEditingController(text: '10');
  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _session;

  @override
  void dispose() { _amountController.dispose(); _pointsController.dispose(); super.dispose(); }

  Future<void> _generate() async {
    final raw = _amountController.text.trim();
    final normalized = raw.contains(',') ? raw.replaceAll('.', '').replaceAll(',', '.') : raw;
    final amount = double.tryParse(normalized);
    final points = int.tryParse(_pointsController.text.trim());
    if (amount == null || amount < 1 || amount > 999999 || points == null || points < 0 || points > 100000) {
      setState(() => _error = 'Informe um valor a partir de R\$ 1,00 e pontos entre 0 e 100.000.');
      return;
    }
    setState(() { _loading = true; _error = null; _session = null; });
    try {
      final session = await _service.createPaymentQrSession(amountCents: (amount * 100).round(), pointsReward: points);
      if (!mounted) return;
      setState(() { _session = session; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final amount = session == null ? 0.0 : ((session['amount_cents'] as num).toDouble() / 100);
    final expires = session == null ? null : DateTime.tryParse(session['expires_at']?.toString() ?? '')?.toLocal();
    return Scaffold(
      appBar: AppBar(title: const Text('Gerar QR Code de pagamento'), leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/company'))),
      body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 500), child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.qr_code_2_rounded, size: 68),
        const SizedBox(height: 16),
        const Text('Receber pagamento e conceder pontos', style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        const Text('Informe o valor da compra e quantos pontos o cliente receberá. O Plim criará um QR Code único. O cliente deverá escaneá-lo pelo próprio aplicativo Plim para abrir a página de pagamento.', textAlign: TextAlign.center),
        const SizedBox(height: 24),
        if (session == null) ...[
          TextField(controller: _amountController, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor que o cliente pagará', prefixText: 'R\$ ', border: OutlineInputBorder())),
          const SizedBox(height: 14),
          TextField(controller: _pointsController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Pontos que o cliente receberá', border: OutlineInputBorder())),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error), textAlign: TextAlign.center)),
          const SizedBox(height: 20),
          SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _loading ? null : _generate, icon: _loading ? const SizedBox(width: 18,height: 18,child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.qr_code_2), label: Text(_loading ? 'Gerando...' : 'Gerar QR Code'))),
        ] else ...[
          Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(children: [
            Text(session['company_name']?.toString() ?? 'Sua empresa', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(NumberFormat.currency(locale: 'pt_BR',symbol: 'R\$').format(amount), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('${session['points_reward']} pontos para o cliente', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 18),
            QrImageView(data: session['qr_data'].toString(), size: 250),
            const SizedBox(height: 10),
            SelectableText(session['qr_data'].toString(), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: session['qr_data'].toString()));
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Código copiado. Você já pode enviá-lo por mensagem.')));
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copiar código para enviar'),
            )),
            const Text('Peça ao cliente para abrir o Plim e escanear este QR Code.', textAlign: TextAlign.center),
            if (expires != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('QR Code válido até ${DateFormat('HH:mm').format(expires)} (10 minutos).', style: Theme.of(context).textTheme.bodySmall)),
          ]))),
          const SizedBox(height: 14),
          SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _loading ? null : () { setState(() { _session = null; _error = null; }); }, icon: const Icon(Icons.add), label: const Text('Gerar outra cobrança'))),
        ],
      ])))),
    );
  }
}
