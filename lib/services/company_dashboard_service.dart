import 'package:supabase_flutter/supabase_flutter.dart';

class CompanyDashboardData {
  final String companyId;
  final String companyName;
  final String? companyDescription;
  final String? companyLogoUrl;

  final int benefitsUsed;
  final int customersServed;

  final int totalQrCodes;
  final int activeQrCodes;
  final int usedQrCodes;
  final int totalLoyaltyCustomers;
  final int receivedLast7DaysCents;

  const CompanyDashboardData({
    required this.companyId,
    required this.companyName,
    this.companyDescription,
    this.companyLogoUrl,
    required this.benefitsUsed,
    required this.customersServed,
    required this.totalQrCodes,
    required this.activeQrCodes,
    required this.usedQrCodes,
    required this.totalLoyaltyCustomers,
    required this.receivedLast7DaysCents,
  });
}

class CompanyDashboardService {
  final SupabaseClient _supabase = Supabase.instance.client;

  Future<CompanyDashboardData> loadDashboard() async {
    final user = _supabase.auth.currentUser;

    if (user == null) {
      throw Exception('Usuário não autenticado.');
    }

    // ============================================================
    // 1. BUSCAR A EMPRESA DO USUÁRIO LOGADO
    // ============================================================

    final company = await _supabase
        .from('companies')
        .select('id, name, description, logo_url')
        .eq('owner_id', user.id)
        .eq('active', true)
        .maybeSingle();

    if (company == null) {
      throw Exception(
        'Nenhuma empresa ativa foi encontrada para este usuário.',
      );
    }

    final companyId = company['id'].toString();

    final sevenDaysAgo = DateTime.now().subtract(const Duration(days: 7)).toUtc();
    final quickResults = await Future.wait([
      _supabase.from('loyalty_accounts').select('customer_id').eq('company_id', companyId).isFilter('left_at', null),
      _supabase.from('payments').select('amount_cents,company_amount_cents,refunded_amount_cents,status').eq('company_id', companyId).eq('provider', 'stripe').inFilter('status', ['paid', 'refunded']).gte('paid_at', sevenDaysAgo.toIso8601String()),
    ]);
    final loyaltyRows = quickResults[0] as List;
    final paymentRows = quickResults[1] as List;
    final totalLoyaltyCustomers = loyaltyRows.map((r) => r['customer_id']).where((id) => id != null).toSet().length;
    var receivedLast7DaysCents = 0;
    for (final payment in paymentRows) {
      final total = (payment['amount_cents'] as num?)?.toInt() ?? 0;
      final companyAmount = (payment['company_amount_cents'] as num?)?.toInt() ?? 0;
      final refunded = (payment['refunded_amount_cents'] as num?)?.toInt() ?? 0;
      final companyRefund = total > 0 ? (companyAmount * refunded / total).round() : 0;
      receivedLast7DaysCents += (companyAmount - companyRefund).clamp(0, companyAmount).toInt();
    }

    // ============================================================
    // 2. BUSCAR TRANSAÇÕES E QR CODES EM PARALELO
    //
    // Só selecionamos as colunas usadas no cálculo. As duas consultas
    // não dependem uma da outra, então executá-las juntas reduz a espera.
    // ============================================================

    final results = await Future.wait([
      _supabase
          .from('loyalty_transactions')
          .select('customer_id, type')
          .eq('company_id', companyId),
      _supabase
          .from('qr_codes')
          .select('active, used_at')
          .eq('company_id', companyId),
    ]);

    final transactions = results[0] as List;
    final qrCodes = results[1] as List;

    // ============================================================
    // 3. CLIENTES ATENDIDOS E BENEFÍCIOS UTILIZADOS
    // ============================================================

    final customerIds = <String>{};
    int benefitsUsed = 0;

    for (final transaction in transactions) {
      final customerId = transaction['customer_id'];
      if (customerId != null) {
        customerIds.add(customerId.toString());
      }
      if (transaction['type']?.toString() == 'redeem') {
        benefitsUsed++;
      }
    }

    // ============================================================
    // 4. CONTABILIZAR QR CODES
    // ============================================================

    int activeQrCodes = 0;
    int usedQrCodes = 0;

    for (final qr in qrCodes) {
      if (qr['active'] == true) activeQrCodes++;
      if (qr['used_at'] != null) usedQrCodes++;
    }

    // ============================================================
    // 6. RETORNAR DADOS
    // ============================================================

    return CompanyDashboardData(
      companyId: companyId,

      companyName: company['name']?.toString() ?? 'Empresa',

      companyDescription: company['description']?.toString(),

      companyLogoUrl: company['logo_url']?.toString(),

      benefitsUsed: benefitsUsed,

      customersServed: customerIds.length,

      totalQrCodes: qrCodes.length,

      activeQrCodes: activeQrCodes,

      usedQrCodes: usedQrCodes,
      totalLoyaltyCustomers: totalLoyaltyCustomers,
      receivedLast7DaysCents: receivedLast7DaysCents,
    );
  }
}
