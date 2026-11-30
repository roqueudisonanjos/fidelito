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
        : await _service.getMyPayments();
      if (!mounted) return;
      setState(() { _items = rows; _loading = false; });
    } catch (e) { if (!mounted) return; setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; }); }
  }

  String _money(dynamic cents) => NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(((cents as num?)?.toDouble() ?? 0) / 100);
  String _date(dynamic value) { final d = DateTime.tryParse(value?.toString() ?? '')?.toLocal(); return d == null ? '—' : DateFormat('dd/MM/yyyy HH:mm').format(d); }
  String _status(String value) => switch (value) { 'paid' => 'Pago', 'pending' => 'Aguardando Pix', 'failed' => 'Falhou', 'refunded' => 'Reembolsado', 'canceled' => 'Cancelado', 'chargeback' => 'Contestação', _ => 'Processando' };
  Color _statusColor(String value) => value == 'paid' ? Colors.green : (value == 'failed' || value == 'refunded' || value == 'chargeback' ? Colors.red : Colors.orange);

  Future<void> _pickDate(bool start) async {
    final picked = await showDatePicker(context: context, initialDate: (start ? _from : _to) ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (picked != null) { setState(() { if (start) { _from = picked; } else { _to = picked; } }); _load(); }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.company ? 'Pagamentos recebidos' : 'Meus pagamentos')),
    body: Column(children: [
      if (widget.company) Padding(padding: const EdgeInsets.fromLTRB(16,12,16,4), child: Column(children: [
        TextField(controller: _nameController, decoration: InputDecoration(labelText: 'Buscar cliente', prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(icon: const Icon(Icons.filter_alt), onPressed: _load)), onSubmitted: (_) => _load()),
        const SizedBox(height: 8), Row(children: [Expanded(child: OutlinedButton(onPressed: () => _pickDate(true), child: Text(_from == null ? 'Data inicial' : DateFormat('dd/MM/yyyy').format(_from!)))), const SizedBox(width: 8), Expanded(child: OutlinedButton(onPressed: () => _pickDate(false), child: Text(_to == null ? 'Data final' : DateFormat('dd/MM/yyyy').format(_to!)))), IconButton(onPressed: () { setState(() { _from=null; _to=null; _nameController.clear(); }); _load(); }, icon: const Icon(Icons.clear))])
      ])),
      Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : _error != null ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center))) : _items.isEmpty ? const Center(child: Text('Nenhum pagamento encontrado.')) : RefreshIndicator(onRefresh: _load, child: ListView.separated(padding: const EdgeInsets.all(12), itemCount: _items.length, separatorBuilder: (_, _) => const SizedBox(height: 8), itemBuilder: (context,i) {
        final p = _items[i]; final status = p['status']?.toString() ?? '';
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
            if (!widget.company && (p['points_reward'] as num? ?? 0) > 0) Text('${p['points_reward']} pontos previstos após confirmação'),
          ]),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text(_money(amount), style: const TextStyle(fontWeight: FontWeight.bold)), if (!widget.company && status == 'pending' && (p['pix_qr_code']?.toString() ?? '').isNotEmpty) const SizedBox(width: 6), if (!widget.company && status == 'pending' && (p['pix_qr_code']?.toString() ?? '').isNotEmpty) const Icon(Icons.qr_code_2, size: 18)]),
        ));
      })))
    ]),
  );
}
