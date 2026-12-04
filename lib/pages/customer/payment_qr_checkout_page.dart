import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_stripe/flutter_stripe.dart' hide Card;
import '../../core/config/app_config.dart';
import '../../services/payment_service.dart';
import '../payments/pix_checkout_dialog.dart';

class CustomerPaymentQrCheckoutPage extends StatefulWidget {
  const CustomerPaymentQrCheckoutPage({super.key, required this.token});
  final String token;
  @override
  State<CustomerPaymentQrCheckoutPage> createState() => _CustomerPaymentQrCheckoutPageState();
}

class _CustomerPaymentQrCheckoutPageState extends State<CustomerPaymentQrCheckoutPage>
    with WidgetsBindingObserver {
  final _service = PaymentService();
  Map<String, dynamic>? _session;
  Map<String, dynamic>? _payment;
  bool _loading = true;
  bool _creatingPayment = false;
  bool _checkingPayment = false;
  String _method = 'pix';
  bool _earnPoints = true;
  bool _loyaltyChoiceMade = false;
  bool _saveCardForNextTime = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _payment != null) {
      _refreshPaymentStatus();
    }
  }

  Future<void> _load() async {
    try {
      final session = await _service.getPaymentQrSession(widget.token);
      if (!mounted) return;
      final isMember = session['is_loyalty_member'] == true;
      setState(() { _session = session; _loading = false; _error = null; _earnPoints = isMember; _loyaltyChoiceMade = isMember; });
      if (!isMember && mounted) await _askLoyaltyChoice();
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  Future<void> _askLoyaltyChoice() async {
    final choice = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Programa de fidelidade'),
        content: Text('Você ainda não participa do programa de fidelidade de ${_session?['company_name'] ?? 'esta empresa'}. Deseja aderir e receber ${_session?['points_reward'] ?? 0} pontos nesta compra ou apenas realizar o pagamento?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Só pagar')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Aderir e pagar')),
        ],
      ),
    );
    if (!mounted) return;
    setState(() { _earnPoints = choice == true; _loyaltyChoiceMade = true; });
  }

  Future<void> _pay() async {
    if (_method == 'card' && !AppConfig.cardPaymentsEnabled) {
      setState(() => _error = 'O pagamento com cartão estará disponível na versão nativa do Plim. Por enquanto, utilize Pix.');
      return;
    }
    if (_method == 'card' && AppConfig.stripePublishableKey.isEmpty) {
      setState(() => _error = 'O pagamento com cartão ainda não está configurado. Informe STRIPE_PUBLISHABLE_KEY na compilação do app.');
      return;
    }
    setState(() { _creatingPayment = true; _error = null; });
    try {
      final payment = await _service.createPaymentForQr(widget.token, paymentMethod: _method, earnPoints: _earnPoints, saveCard: _method == 'card' && _saveCardForNextTime);
      if (!mounted) return;
      setState(() { _payment = payment; _creatingPayment = false; });

      if (_method == 'pix') {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => PixCheckoutDialog(payment: payment),
        );
      } else {
        final secret = payment['payment_intent_client_secret']?.toString() ?? '';
        if (secret.isEmpty) throw Exception('A Stripe não retornou os dados para abrir o pagamento com cartão.');
        await _presentCardPayment(payment);
      }
      if (!mounted) return;
      await _watchPaymentStatus();
    } on StripeException catch (e) {
      if (!mounted) return;
      if (e.error.code == FailureCode.Canceled) {
        setState(() => _error = 'Pagamento cancelado. Você pode tentar novamente pelo histórico ou solicitar uma nova cobrança à empresa.');
      } else {
        setState(() => _error = e.error.localizedMessage ?? 'Não foi possível concluir o pagamento com cartão.');
      }
      setState(() => _creatingPayment = false);
    } catch (e) {
      if (!mounted) return;
      setState(() { _creatingPayment = false; _error = e.toString().replaceFirst('Exception: ', ''); });
      if (_payment != null) _watchPaymentStatus();
    }
  }

  Future<void> _presentCardPayment(Map<String, dynamic> payment) async {
    final secret = payment['payment_intent_client_secret']?.toString() ?? '';
    if (secret.isEmpty) throw Exception('A Stripe não retornou os dados para abrir o pagamento com cartão.');
    final customerId = payment['stripe_customer_id']?.toString();
    final ephemeralKey = payment['stripe_ephemeral_key']?.toString();
    await Stripe.instance.initPaymentSheet(
      paymentSheetParameters: SetupPaymentSheetParameters(
        paymentIntentClientSecret: secret,
        customerId: customerId?.isNotEmpty == true ? customerId : null,
        customerEphemeralKeySecret: ephemeralKey?.isNotEmpty == true ? ephemeralKey : null,
        merchantDisplayName: 'Plim',
        style: ThemeMode.system,
        returnURL: 'plim://stripe-redirect',
      ),
    );
    await Stripe.instance.presentPaymentSheet();
  }

  Future<void> _retryCardPayment() async {
    final payment = _payment;
    if (payment == null || (payment['payment_intent_client_secret']?.toString() ?? '').isEmpty) return;
    setState(() => _error = null);
    try {
      await _presentCardPayment(payment);
      if (mounted) await _watchPaymentStatus();
    } on StripeException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.error.localizedMessage ?? 'Não foi possível concluir o pagamento.');
    }
  }

  Future<void> _refreshPaymentStatus() async {
    if (_payment == null || _checkingPayment || !mounted) return;
    setState(() => _checkingPayment = true);
    try {
      final latest = await _service.getCustomerPaymentStatus(_payment!['id'].toString());
      if (!mounted) return;
      setState(() { _payment = {...?_payment, ...latest}; _checkingPayment = false; });
    } catch (_) {
      if (mounted) setState(() => _checkingPayment = false);
    }
  }

  Future<void> _watchPaymentStatus() async {
    if (_payment == null) return;
    for (var i = 0; i < 45 && mounted; i++) {
      await _refreshPaymentStatus();
      if (!mounted ||
          _payment?['status'] == 'paid' ||
          _payment?['status'] == 'refunded' ||
          _payment?['status'] == 'failed' ||
          _payment?['status'] == 'canceled') {
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  String _money(dynamic cents) => NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$')
      .format(((cents as num?)?.toDouble() ?? 0) / 100);

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final payment = _payment;
    final amount = session == null ? 0.0 : (session['amount_cents'] as num).toDouble() / 100;
    final paid = payment?['status'] == 'paid';
    if (paid) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pagamento confirmado')),
        body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(padding: const EdgeInsets.all(28), child: Column(
            mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.check_circle, color: Colors.green, size: 88),
              const SizedBox(height: 18),
              Text('Pagamento realizado!', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Text(_money(payment?['amount_cents']), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(payment?['companies'] is Map ? (payment!['companies']['name']?.toString() ?? 'Empresa') : 'Empresa'),
              const SizedBox(height: 18),
              Card(child: Padding(padding: const EdgeInsets.all(18), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.card_giftcard, color: Colors.green), const SizedBox(width: 8),
                Text(payment?['loyalty_opt_in'] == false ? 'Pagamento concluído sem adesão ao programa' : '${payment?['points_reward'] ?? 0} pontos creditados', style: const TextStyle(fontWeight: FontWeight.bold)),
              ]))),
              const SizedBox(height: 18),
              FilledButton(onPressed: () => context.go('/'), child: const Text('Voltar ao início')),
            ],
          )),
        )),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Confirmar pagamento')),
      body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Padding(
        padding: const EdgeInsets.all(24),
        child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && session == null
            ? Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.error_outline,size:56),const SizedBox(height:12),Text(_error!,textAlign:TextAlign.center),const SizedBox(height:16),FilledButton(onPressed: _load,child: const Text('Tentar novamente'))])
            : payment != null
              ? Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.hourglass_top, size: 64),
                  const SizedBox(height: 16),
                  const Text('Aguardando confirmação', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  const Text('Assim que a Stripe confirmar o pagamento, seus pontos serão creditados e esta tela será atualizada. Se você acabou de voltar do banco, toque em verificar.', textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  if (_checkingPayment) const CircularProgressIndicator(),
                  const SizedBox(height: 12),
                  FilledButton.icon(onPressed: _checkingPayment ? null : _refreshPaymentStatus, icon: const Icon(Icons.refresh), label: const Text('Já paguei, verificar')),
                  if (AppConfig.cardPaymentsEnabled && payment['payment_method'] == 'card' && payment['status'] != 'paid')
                    OutlinedButton.icon(onPressed: _retryCardPayment, icon: const Icon(Icons.credit_card), label: const Text('Tentar cartão novamente')),
                  if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, textAlign: TextAlign.center)),
                  TextButton(onPressed: () => context.pop(), child: const Text('Fechar')),
                ])
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.receipt_long_outlined,size:64),const SizedBox(height:16),
                  const Text('Confira os dados da cobrança',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold),textAlign:TextAlign.center),const SizedBox(height:22),
                  Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(children: [
                    Text(session?['company_name']?.toString() ?? 'Empresa',style:Theme.of(context).textTheme.titleLarge,textAlign:TextAlign.center),const SizedBox(height:18),
                    Text(NumberFormat.currency(locale:'pt_BR',symbol:'R\$').format(amount),style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.bold)),
                    const SizedBox(height:12),const Divider(),const SizedBox(height:8),
                    if (session?['is_loyalty_member'] == true || _earnPoints) Row(mainAxisAlignment:MainAxisAlignment.center,children:[const Icon(Icons.card_giftcard,color:Colors.green),const SizedBox(width:8),Text('Você receberá ${session?['points_reward']} pontos',style:const TextStyle(fontWeight:FontWeight.bold))]) else const Text('Você escolheu apenas pagar. Esta compra não concederá pontos.'),
                  ]))),
                  const SizedBox(height: 18),
                  const Align(alignment: Alignment.centerLeft, child: Text('Forma de pagamento', style: TextStyle(fontWeight: FontWeight.bold))),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: [
                        const ButtonSegment<String>(
                          value: 'pix',
                          label: Text('Pix'),
                          icon: Icon(Icons.pix),
                        ),
                        if (AppConfig.cardPaymentsEnabled)
                          const ButtonSegment<String>(
                            value: 'card',
                            label: Text('Cartão'),
                            icon: Icon(Icons.credit_card),
                          ),
                      ],
                      selected: {_method},
                      onSelectionChanged: _creatingPayment
                          ? null
                          : (selection) => setState(() => _method = selection.first),
                    ),
                  ),
                  if (_method == 'card')
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _saveCardForNextTime,
                      onChanged: _creatingPayment ? null : (value) => setState(() => _saveCardForNextTime = value ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('Salvar cartão para próximos pagamentos'),
                      subtitle: const Text('Ao marcar, você autoriza a Stripe a guardar o cartão para reutilização. O Plim não armazena o número completo nem o código de segurança.'),
                    ),
                  const Padding(padding: EdgeInsets.only(top: 8), child: Text('A cobrança ficará vinculada à sua conta Plim. Os pontos, quando aplicáveis, serão liberados somente após a confirmação do pagamento.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey))),
                  if (_error != null) Padding(padding: const EdgeInsets.only(top:12),child:Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error),textAlign:TextAlign.center)),
                  const SizedBox(height:20),
                  SizedBox(width:double.infinity,child:FilledButton.icon(onPressed: (_creatingPayment || !_loyaltyChoiceMade) ? null : _pay,icon:_creatingPayment?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):Icon(_method=='pix'?Icons.pix:Icons.credit_card),label:Text(_creatingPayment?'Preparando pagamento...':_method=='pix'?'Continuar com Pix':'Continuar com cartão'))),
                  const SizedBox(height:8),TextButton(onPressed:()=>context.pop(),child:const Text('Voltar')),
                ]),
      ))),
    );
  }
}
