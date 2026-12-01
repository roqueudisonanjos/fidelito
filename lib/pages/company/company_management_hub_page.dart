import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../widgets/company/company_bottom_navigation.dart';
import '../../widgets/company/stripe_connection_card.dart';

class CompanyManagementHubPage extends StatelessWidget {
  const CompanyManagementHubPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      bottomNavigationBar: const CompanyBottomNavigation(selectedIndex: 1),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 32),
        children: [
          Text('Gestão', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text('Acompanhe o desempenho e gerencie seus clientes.', style: TextStyle(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 18),
          const StripeConnectionCard(),
          const SizedBox(height: 14),
          _ManagementTile(
            icon: Icons.insights_rounded,
            title: 'Dashboard',
            subtitle: 'Recebimentos, clientes fidelizados e desempenho',
            color: scheme.primary,
            onTap: () => context.push('/company/dashboard'),
          ),
          const SizedBox(height: 14),
          _ManagementTile(
            icon: Icons.groups_rounded,
            title: 'Meus clientes',
            subtitle: 'Consulte pontos, recompensas e participantes',
            color: const Color(0xFF16865B),
            onTap: () => context.push('/company/customers'),
          ),
        ],
      ),
    );
  }
}

class _ManagementTile extends StatelessWidget {
  const _ManagementTile({required this.icon, required this.title, required this.subtitle, required this.color, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    borderRadius: BorderRadius.circular(22),
    child: InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant)),
        child: Row(children: [
          Container(width: 58, height: 58, decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(18)), child: Icon(icon, color: color, size: 30)),
          const SizedBox(width: 16),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), const SizedBox(height: 5), Text(subtitle, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 13))])),
          const Icon(Icons.arrow_forward_ios_rounded, size: 17),
        ]),
      ),
    ),
  );
}
