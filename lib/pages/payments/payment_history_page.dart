import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/payment_service.dart';
import 'pix_checkout_dialog.dart';

class PaymentHistoryPage extends StatefulWidget {
  const PaymentHistoryPage({super.key, this.company = false});
  final bool company;
  @override
  State<PaymentHistoryPage> createState() => _PaymentHistoryPageState();
}

class _PaymentHistoryPageState extends State<PaymentHistoryPage> {
  final _service = PaymentService();
  final _nameController = TextEditingController();
  DateTime? _from, _to;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _nameController.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = widget.company
        ? await _service.getCompanyPayments(from: _from, to: _to, customerName: _nameController.text)
        : await _service.getMyPayments(from: _from, to: _to);
      if (!mounted) return;
      setState(() { _items = rows; _loading = false; });
    } catch (e) { if (!mounted) return; setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; }); }
  }

  String _money(dynamic cents) => NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(((cents as num?)?.toDouble() ?? 0) / 100);
  String _date(dynamic value) { final d = DateTime.tryParse(value?.toString() ?? '')?.toLocal(); return d == null ? '—' : DateFormat('dd/MM/yyyy HH:mm').format(d); }
  String _status(String value) => switch (value) { 'paid' => 'Pago', 'pending' => 'Aguardando Pix', 'failed' => 'Falhou', 'refunded' => 'Reembolsado', 'refund_pending' => 'Reembolso pendente', 'canceled' => 'Cancelado', 'chargeback' => 'Contestação', _ => 'Processando' };
  DateTime? _refundDeadline(Map<String, dynamic> payment) {
    final paidAt = DateTime.tryParse(payment['paid_at']?.toString() ?? '')?.toLocal();
    return paidAt?.add(const Duration(days: 7));
  }
  bool _canRequestRefund(Map<String, dynamic> payment, String status) {
    if (widget.company || status != 'paid' || payment['provider'] != 'stripe') return false;
    if (payment['refund_status'] == 'succeeded' || payment['refund_status'] == 'processing' || payment['refund_status'] == 'pending') return false;
    if (payment['refund_request_status'] == 'requested' || payment['refund_request_status'] == 'approved') return false;
    final deadline = _refundDeadline(payment);
    return deadline != null && !DateTime.now().isAfter(deadline);
  }
  Color _statusColor(String value) => value == 'paid' ? Colors.green : (value == 'failed' || value == 'refunded' || value == 'chargeback' ? Colors.red : Colors.orange);

  Future<void> _pickDate(bool start) async {
    final picked = await showDatePicker(context: context, initialDate: (start ? _from : _to) ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (picked != null) { setState(() { if (start) { _from = picked; } else { _to = picked; } }); _load(); }
  }

  Future<void> _requestRefund(Map<String, dynamic> payment) async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Solicitar reembolso'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Valor: ${_money(payment['amount_cents'])}'),
          const SizedBox(height: 12),
          TextField(controller: controller, maxLength: 500, maxLines: 3,
            decoration: const InputDecoration(labelText: 'Motivo da solicitação', hintText: 'Explique por que deseja o reembolso', border: OutlineInputBorder())),
          const SizedBox(height: 6),
          const Text('A empresa analisará sua solicitação. O reembolso só será processado após a aprovação.', style: TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Enviar solicitação')),
        ],
      ),
    );
    if (confirmed != true || !mounted) { controller.dispose(); return; }
    if (controller.text.trim().isEmpty) {
      controller.dispose();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe o motivo da solicitação.')));
      return;
    }
    try {
      await _service.requestCustomerRefund(paymentId: payment['id'].toString(), reason: controller.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Solicitação enviada para a empresa.')));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    } finally { controller.dispose(); }
  }

  Future<void> _decideRefund(Map<String, dynamic> payment, {required bool approve}) async {
    final reasonController = TextEditingController();
    final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text(approve ? 'Aprovar reembolso?' : 'Recusar solicitação?'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Cliente: ${payment['customer_name_snapshot'] ?? '—'}'),
        Text('Valor: ${_money(payment['amount_cents'])}'),
        if (!approve) ...[const SizedBox(height: 8), TextField(controller: reasonController, maxLength: 500, maxLines: 3, decoration: const InputDecoration(labelText: 'Motivo da recusa (opcional)', border: OutlineInputBorder()))],
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Voltar')),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(approve ? 'Aprovar e reembolsar' : 'Recusar'))],
    ));
    if (confirmed != true || !mounted) { reasonController.dispose(); return; }
    try {
      if (approve) {
        await _service.refundCompanyPayment(paymentId: payment['id'].toString(), reason: payment['refund_request_reason']?.toString());
      } else {
        await _service.rejectCustomerRefund(paymentId: payment['id'].toString(), reason: reasonController.text.trim());
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(approve ? 'Reembolso aprovado e enviado à Stripe.' : 'Solicitação recusada.')));
      await _load();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    } finally { reasonController.dispose(); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.company ? 'Pagamentos recebidos' : 'Meus pagamentos')),
    body: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16,12,16,4), child: Column(children: [
        if (widget.company) TextField(controller: _nameController, decoration: InputDecoration(labelText: 'Buscar cliente', prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(icon: const Icon(Icons.filter_alt), onPressed: _load)), onSubmitted: (_) => _load()),
        const SizedBox(height: 8), Row(children: [Expanded(child: OutlinedButton(onPressed: () => _pickDate(true), child: Text(_from == null ? 'Data inicial' : DateFormat('dd/MM/yyyy').format(_from!)))), const SizedBox(width: 8), Expanded(child: OutlinedButton(onPressed: () => _pickDate(false), child: Text(_to == null ? 'Data final' : DateFormat('dd/MM/yyyy').format(_to!)))), IconButton(onPressed: () { setState(() { _from=null; _to=null; _nameController.clear(); }); _load(); }, icon: const Icon(Icons.clear))])
      ])),
      Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : _error != null ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center))) : _items.isEmpty ? const Center(child: Text('Nenhum pagamento encontrado.')) : RefreshIndicator(onRefresh: _load, child: ListView.separated(padding: const EdgeInsets.all(12), itemCount: _items.length, separatorBuilder: (_, _) => const SizedBox(height: 8), itemBuilder: (context,i) {
        final p = _items[i];
        final rawStatus = p['status']?.toString() ?? '';
        final refundState = p['refund_status']?.toString();
        final status = rawStatus == 'refunded' || refundState == 'succeeded'
            ? 'refunded'
            : ((refundState == 'processing' || refundState == 'pending') ? 'refund_pending' : rawStatus);
        final amount = widget.company ? p['company_amount_cents'] : p['amount_cents'];
        return Card(child: ListTile(
          onTap: !widget.company && status == 'pending' && (p['pix_qr_code']?.toString() ?? '').isNotEmpty
              ? () => showDialog<void>(context: context, builder: (_) => PixCheckoutDialog(payment: p))
              : null,
          leading: CircleAvatar(child: Icon(widget.company ? Icons.south_west : Icons.shopping_bag_outlined)),
          title: Text(p['offer_title_snapshot']?.toString() ?? 'Compra', maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (widget.company) Text('Cliente: ${p['customer_name_snapshot'] ?? '—'}') else Text('Empresa: ${(p['companies'] is Map ? p['companies']['name'] : null) ?? '—'}'),
            Text(_date(p['created_at'])),
            Text(_status(status), style: TextStyle(color: _statusColor(status), fontWeight: FontWeight.w600)),
            if (p['refund_request_status'] == 'requested') const Text('Solicitação de reembolso em análise', style: TextStyle(color: Colors.orange, fontWeight: FontWeight.w600)),
            if (p['refund_request_status'] == 'rejected') Text('Reembolso recusado${(p['refund_decision_reason'] ?? '').toString().isEmpty ? '' : ': ${p['refund_decision_reason']}'}', style: const TextStyle(color: Colors.red)),
            if (!widget.company && status == 'paid' && p['provider'] == 'stripe' && p['refund_request_status'] != 'requested' && p['refund_request_status'] != 'approved') ...[
              if (_refundDeadline(p) != null && _canRequestRefund(p, status))
                Text('Solicite em até 7 dias após o pagamento. Prazo até ${DateFormat('dd/MM/yyyy HH:mm').format(_refundDeadline(p)!)}.', style: const TextStyle(fontSize: 12, color: Colors.black54))
              else if (_refundDeadline(p) != null)
                const Text('Prazo de 7 dias para solicitar reembolso encerrado.', style: TextStyle(fontSize: 12, color: Colors.red)),
            ],
            if ((p['refund_request_reason'] ?? '').toString().isNotEmpty) Text('Motivo da solicitação: ${p['refund_request_reason']}'),
            if (widget.company && p['refund_request_status'] == 'requested') Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 8, children: [TextButton(onPressed: () => _decideRefund(p, approve: true), child: const Text('Aprovar reembolso')), TextButton(onPressed: () => _decideRefund(p, approve: false), style: TextButton.styleFrom(foregroundColor: Colors.red), child: const Text('Recusar'))])),
            if (!widget.company && (p['points_reward'] as num? ?? 0) > 0) Text('${p['points_reward']} pontos previstos após confirmação'),
          ]),
          trailing: widget.company
              ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_money(amount), style: const TextStyle(fontWeight: FontWeight.bold)),
                  if (p['refund_status'] == 'processing' || p['refund_status'] == 'pending')
                    const Text('Reembolso pendente', style: TextStyle(fontSize: 10, color: Colors.orange)),
                ])
              : Row(mainAxisSize: MainAxisSize.min, children: [Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [Text(_money(amount), style: const TextStyle(fontWeight: FontWeight.bold)), if (_canRequestRefund(p, status)) TextButton(onPressed: () => _requestRefund(p), style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 28)), child: const Text('Solicitar reembolso'))]), if (status == 'pending' && (p['pix_qr_code']?.toString() ?? '').isNotEmpty) const SizedBox(width: 6), if (status == 'pending' && (p['pix_qr_code']?.toString() ?? '').isNotEmpty) const Icon(Icons.qr_code_2, size: 18)]),
        ));
      })))
    ]),
  );
}
