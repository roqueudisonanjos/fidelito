import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:intl/intl.dart';

class PixCheckoutDialog extends StatelessWidget {
  const PixCheckoutDialog({super.key, required this.payment});
  final Map<String, dynamic> payment;
  @override
  Widget build(BuildContext context) {
    final code = payment['pix_qr_code']?.toString() ?? '';
    final amount = ((payment['amount_cents'] as num?)?.toDouble() ?? 0) / 100;
    final expiresAt = DateTime.tryParse(payment['pix_expires_at']?.toString() ?? '')?.toLocal();
    return AlertDialog(
      title: const Text('Pague com Pix'),
      content: SizedBox(width: 380, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (code.isNotEmpty) QrImageView(data: code, size: 210) else const Icon(Icons.hourglass_top, size: 64),
        const SizedBox(height: 12),
        Text(NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(amount), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('Abra o aplicativo do seu banco, escaneie o QR Code ou copie o código Pix. Os pontos serão creditados somente após a confirmação da Stripe.', textAlign: TextAlign.center),
        if (expiresAt != null) ...[
          const SizedBox(height: 6),
          Text('Este Pix expira em ${DateFormat('dd/MM/yyyy HH:mm').format(expiresAt)}', style: Theme.of(context).textTheme.bodySmall),
        ],
        const SizedBox(height: 12),
        if (code.isNotEmpty) SelectableText(code, style: const TextStyle(fontSize: 12)),
        if (code.isNotEmpty) OutlinedButton.icon(onPressed: () { Clipboard.setData(ClipboardData(text: code)); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Código Pix copiado.'))); }, icon: const Icon(Icons.copy), label: const Text('Copiar Pix copia e cola')),
        if (payment['pix_qr_code_url'] != null) Text('QR Code também disponível no link retornado pela Stripe.', style: Theme.of(context).textTheme.bodySmall),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Fechar'))],
    );
  }
}
