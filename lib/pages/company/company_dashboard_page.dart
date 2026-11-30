import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/dashboard_service.dart';
import '../../services/payment_service.dart';
import '../../widgets/company/company_bottom_navigation.dart';

class CompanyDashboardPage extends StatefulWidget {
  const CompanyDashboardPage({super.key});

  @override
  State<CompanyDashboardPage> createState() => _CompanyDashboardPageState();
}

class _CompanyDashboardPageState extends State<CompanyDashboardPage> {
  final DashboardService _service = DashboardService();
  final PaymentService _paymentService = PaymentService();
  Map<String, dynamic>? _stripeConnection;
  bool _stripeLoading = true;
  bool _stripeConnecting = false;
  String? _stripeError;

  bool _loading = true;

  String? _error;

  Map<String, dynamic>? _data;

  @override
  void initState() {
    super.initState();

    _loadDashboard();
    _loadStripeConnection();
  }

  Future<void> _loadDashboard() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final data = await _service.getDashboard();

      if (!mounted) return;

      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;

        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }


  Future<void> _loadStripeConnection() async {
    try {
      final status = await _paymentService.getStripeConnectionStatus();
      if (!mounted) return;
      setState(() { _stripeConnection = status; _stripeLoading = false; _stripeError = null; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _stripeLoading = false; _stripeError = e.toString().replaceFirst('Exception: ', ''); });
    }
  }

  Future<void> _connectStripe() async {
    setState(() => _stripeConnecting = true);
    try {
      final link = await _paymentService.createStripeOnboardingLink();
      final uri = Uri.parse(link);
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('Não foi possível abrir o cadastro da Stripe no navegador.');
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    } finally {
      if (mounted) setState(() => _stripeConnecting = false);
    }
  }

  Widget _buildStripeCard() {
    final connected = _stripeConnection?['stripe_account_status'] == 'active' && _stripeConnection?['transfers_enabled'] == true;
    final hasAccount = (_stripeConnection?['stripe_account_id']?.toString() ?? '').isNotEmpty;
    final status = connected ? 'Conta conectada e apta a receber pagamentos' : (hasAccount ? 'Cadastro pendente de conclusão' : 'Ainda não conectada');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.account_balance_wallet_outlined, size: 28),
            const SizedBox(width: 10),
            const Expanded(child: Text('Recebimentos pelo Plim', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            if (connected) const Icon(Icons.check_circle, color: Colors.green),
          ]),
          const SizedBox(height: 8),
          Text(_stripeLoading ? 'Verificando conexão...' : (_stripeError ?? status), style: const TextStyle(color: Colors.grey)),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: OutlinedButton.icon(
            onPressed: _stripeLoading || _stripeConnecting ? null : _connectStripe,
            icon: _stripeConnecting ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.open_in_new),
            label: Text(_stripeConnecting ? 'Abrindo Stripe...' : (connected ? 'Atualizar cadastro Stripe' : (hasAccount ? 'Continuar cadastro Stripe' : 'Conectar conta Stripe'))),
          )),
          if (hasAccount && !connected) ...[
            const SizedBox(height: 4),
            TextButton(onPressed: _loadStripeConnection, child: const Text('Atualizar status')),
          ],
          const SizedBox(height: 4),
          const Text('Os pagamentos feitos no atendimento serão divididos automaticamente: 97% para sua empresa e 3% para o Plim.', style: TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: TextButton.icon(
            onPressed: () => context.push('/company/payments'),
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('Ver pagamentos recebidos'),
          )),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
      ),
      bottomNavigationBar: const CompanyBottomNavigation(selectedIndex: 1),

      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return _buildError();
    }

    return RefreshIndicator(
      onRefresh: () async { await _loadDashboard(); await _loadStripeConnection(); },

      child: ListView(
        padding: const EdgeInsets.all(20),

        children: [
          _buildHeader(),

          const SizedBox(height: 24),

          _buildMainStats(),

          const SizedBox(height: 20),

          _buildStripeCard(),

          const SizedBox(height: 28),

          _buildCustomersButton(),

          const SizedBox(height: 28),

          _buildBenefitsStats(),

          const SizedBox(height: 28),

          _buildPopularPromotions(),

          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _buildCustomersButton() {
    return SizedBox(
      width: double.infinity,
      height: 64,
      child: ElevatedButton.icon(
        onPressed: () async {
          await context.push('/company/customers');
        },
        icon: const Icon(Icons.people_alt_rounded, size: 26),
        label: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Meus clientes',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            Text(
              'Ver clientes, pontos e recompensas',
              style: TextStyle(fontSize: 11),
            ),
          ],
        ),
        style: ElevatedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final company = _data?['company'] as Map<String, dynamic>?;

    final name = company?['name'] ?? 'Sua empresa';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Text(
          'Dashboard',
          style: Theme.of(
            context,
          ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.bold),
        ),

        const SizedBox(height: 6),

        Text(
          name.toString(),
          style: const TextStyle(color: Colors.grey, fontSize: 16),
        ),
      ],
    );
  }

  Widget _buildMainStats() {
    final customers = _data?['customers'] ?? 0;

    final pointsEarned = _data?['points_earned'] ?? 0;

    final transactions = _data?['transactions'] ?? 0;

    final redemptions = _data?['redemptions'] ?? 0;

    return GridView.count(
      crossAxisCount: 2,

      crossAxisSpacing: 12,

      mainAxisSpacing: 12,

      shrinkWrap: true,

      physics: const NeverScrollableScrollPhysics(),

      childAspectRatio: 1.45,

      children: [
        _buildStatCard(
          icon: Icons.people_outline,
          title: 'Clientes',
          value: customers.toString(),
        ),

        _buildStatCard(
          icon: Icons.stars_outlined,
          title: 'Pontos distribuídos',
          value: pointsEarned.toString(),
        ),

        _buildStatCard(
          icon: Icons.swap_horiz,
          title: 'Transações',
          value: transactions.toString(),
        ),

        _buildStatCard(
          icon: Icons.card_giftcard_outlined,
          title: 'Resgates',
          value: redemptions.toString(),
        ),
      ],
    );
  }

  Widget _buildStatCard({
    required IconData icon,
    required String title,
    required String value,
  }) {
    return Card(
      elevation: 0,

      child: Padding(
        padding: const EdgeInsets.all(16),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,

          children: [
            Icon(icon, size: 28, color: Theme.of(context).colorScheme.primary),

            const Spacer(),

            Text(
              value,
              style: const TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 3),

            Text(
              title,
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBenefitsStats() {
    final available = _data?['available_benefits'] ?? 0;

    final used = _data?['used_benefits'] ?? 0;

    final cancelled = _data?['cancelled_benefits'] ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        const Text(
          'Recompensas',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
        ),

        const SizedBox(height: 14),

        Card(
          child: Column(
            children: [
              _buildBenefitRow(
                icon: Icons.pending_actions,
                title: 'Disponíveis',
                value: available,
              ),

              const Divider(height: 1),

              _buildBenefitRow(
                icon: Icons.check_circle_outline,
                title: 'Utilizados',
                value: used,
              ),

              const Divider(height: 1),

              _buildBenefitRow(
                icon: Icons.cancel_outlined,
                title: 'Cancelados',
                value: cancelled,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBenefitRow({
    required IconData icon,
    required String title,
    required int value,
  }) {
    return ListTile(
      leading: Icon(icon),

      title: Text(title),

      trailing: Text(
        value.toString(),
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
      ),
    );
  }

  Widget _buildPopularPromotions() {
    final promotions = (_data?['popular_promotions'] as List?) ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        const Text(
          'Recompensas mais resgatados',
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
        ),

        const SizedBox(height: 14),

        if (promotions.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(18),

              child: Text('Ainda não existem resgates.'),
            ),
          )
        else
          ...promotions.take(5).map((promotion) {
            final title = promotion['title'].toString();

            final count = promotion['redemptions'] as int;

            return Card(
              margin: const EdgeInsets.only(bottom: 8),

              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.card_giftcard)),

                title: Text(title),

                trailing: Text(
                  '$count resgates',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            );
          }),

        SizedBox(
          width: double.infinity,
          height: 54,
          child: OutlinedButton.icon(
            onPressed: () async {
              final company = _data?['company'] as Map<String, dynamic>?;

              final companyId = company?['id']?.toString();

              if (companyId == null ||
                  companyId.isEmpty ||
                  companyId == 'null') {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Não foi possível identificar a empresa.'),
                  ),
                );
                return;
              }

              await context.push('/company/reports?companyId=$companyId');
            },
            icon: const Icon(Icons.bar_chart),
            label: const Text(
              'Relatórios de movimentações',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),

        child: Column(
          mainAxisSize: MainAxisSize.min,

          children: [
            const Icon(Icons.error_outline, size: 50),

            const SizedBox(height: 16),

            Text(_error!, textAlign: TextAlign.center),

            const SizedBox(height: 16),

            ElevatedButton(
              onPressed: _loadDashboard,
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }
}
