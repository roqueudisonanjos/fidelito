import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import '../../services/payment_service.dart';
import '../payments/pix_checkout_dialog.dart';

class CustomerPaymentQrCheckoutPage extends StatefulWidget {
  const CustomerPaymentQrCheckoutPage({super.key, required this.token});
  final String token;
  @override
  State<CustomerPaymentQrCheckoutPage> createState() => _CustomerPaymentQrCheckoutPageState();
}

class _CustomerPaymentQrCheckoutPageState extends State<CustomerPaymentQrCheckoutPage> {
  final _service = PaymentService();
  Map<String, dynamic>? _session;
  bool _loading = true;
  bool _creatingPayment = false;
  bool _paymentCreated = false;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final session = await _service.getPaymentQrSession(widget.token);
      if (!mounted) return;
      setState(() { _session = session; _loading = false; _error = null; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  Future<void> _pay() async {
    setState(() { _creatingPayment = true; _error = null; });
    try {
      final payment = await _service.createPixPaymentForQr(widget.token);
      if (!mounted) return;
      setState(() { _creatingPayment = false; _paymentCreated = true; });
      await showDialog<void>(context: context, barrierDismissible: false, builder: (_) => PixCheckoutDialog(payment: payment));
    } catch (e) {
      if (!mounted) return;
      setState(() { _creatingPayment = false; _error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final amount = session == null ? 0.0 : (session['amount_cents'] as num).toDouble() / 100;
    return Scaffold(
      appBar: AppBar(title: const Text('Confirmar pagamento')),
      body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Padding(padding: const EdgeInsets.all(24), child: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null && session == null
          ? Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.error_outline,size:56),const SizedBox(height:12),Text(_error!,textAlign:TextAlign.center),const SizedBox(height:16),FilledButton(onPressed: _load,child: const Text('Tentar novamente'))])
          : Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.receipt_long_outlined,size:64),const SizedBox(height:16),
            const Text('Confira os dados da cobrança',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold),textAlign:TextAlign.center),const SizedBox(height:22),
            Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(children: [
              Text(session?['company_name']?.toString() ?? 'Empresa',style:Theme.of(context).textTheme.titleLarge,textAlign:TextAlign.center),const SizedBox(height:18),
              Text(NumberFormat.currency(locale:'pt_BR',symbol:'R\$').format(amount),style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.bold)),
              const SizedBox(height:12),const Divider(),const SizedBox(height:8),
              Row(mainAxisAlignment:MainAxisAlignment.center,children:[const Icon(Icons.card_giftcard,color:Colors.green),const SizedBox(width:8),Text('Você receberá ${session?['points_reward']} pontos',style:const TextStyle(fontWeight:FontWeight.bold))]),
            ]))),
            const Padding(padding: EdgeInsets.only(top: 12), child: Text('Ao continuar, esta cobrança ficará vinculada à sua conta Plim e não poderá ser utilizada por outro cliente.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey))),
            if (_error != null) Padding(padding: const EdgeInsets.only(top:12),child:Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error),textAlign:TextAlign.center)),
            if (_paymentCreated) const Padding(padding:EdgeInsets.only(top:14),child:Text('O Pix foi gerado. Se você fechou a tela de pagamento, consulte seu histórico de pagamentos.',textAlign:TextAlign.center)),
            const SizedBox(height:20),
            SizedBox(width:double.infinity,child:FilledButton.icon(onPressed: _creatingPayment || _paymentCreated ? null : _pay,icon:_creatingPayment?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.pix),label:Text(_creatingPayment?'Preparando Pix...':_paymentCreated?'Pix já gerado':'Continuar para pagamento'))),
            const SizedBox(height:8),TextButton(onPressed:()=>context.pop(),child:const Text('Voltar')),
          ]),
      ))),
    );
  }
}
