import 'package:supabase_flutter/supabase_flutter.dart';

class PaymentService {
  final SupabaseClient _db = Supabase.instance.client;

  Map<String, dynamic> _functionData(dynamic result, String fallback) {
    final data = result.data;
    if (result.status < 200 || result.status >= 300) {
      throw Exception(data is Map ? (data['error'] ?? fallback) : fallback);
    }
    if (data is! Map) throw Exception(fallback);
    final mapped = Map<String, dynamic>.from(data);
    if (mapped['error'] != null) throw Exception(mapped['error'].toString());
    return mapped;
  }

  Future<Map<String, dynamic>> createPaymentQrSession({required int amountCents, required int pointsReward}) async {
    final result = await _db.functions.invoke('create-stripe-payment-qr', body: {
      'amount_cents': amountCents,
      'points_reward': pointsReward,
    });
    final data = _functionData(result, 'Não foi possível gerar o QR Code.');
    return Map<String, dynamic>.from(data['session'] as Map);
  }

  Future<Map<String, dynamic>> getPaymentQrSession(String token) async {
    final result = await _db.functions.invoke('get-stripe-payment-qr', body: {'token': token});
    final data = _functionData(result, 'Não foi possível consultar esta cobrança.');
    return Map<String, dynamic>.from(data['session'] as Map);
  }

  Future<Map<String, dynamic>> createPixPaymentForQr(String token) async {
    final result = await _db.functions.invoke('create-stripe-pix-payment', body: {'token': token});
    final data = _functionData(result, 'Não foi possível iniciar o pagamento.');
    return Map<String, dynamic>.from(data['payment'] as Map);
  }

  Future<String> createStripeOnboardingLink() async {
    final result = await _db.functions.invoke('stripe-connect-onboarding', body: const {});
    final data = _functionData(result, 'Não foi possível conectar à Stripe.');
    final url = data['url']?.toString();
    if (url == null || url.isEmpty) throw Exception('A Stripe não retornou o link de cadastro.');
    return url;
  }

  Future<Map<String, dynamic>?> getStripeConnectionStatus() async {
    final result = await _db.functions.invoke('stripe-connect-status', body: const {});
    final data = _functionData(result, 'Não foi possível consultar a conexão Stripe.');
    final account = data['account'];
    return account == null ? null : Map<String, dynamic>.from(account as Map);
  }

  Future<List<Map<String, dynamic>>> getMyPayments() async {
    final user = _db.auth.currentUser;
    if (user == null) throw Exception('Faça login para consultar seus pagamentos.');
    final rows = await _db.from('payments').select('id,status,amount_cents,points_reward,offer_title_snapshot,created_at,paid_at,company_id,companies(name),pix_qr_code,pix_qr_code_url,pix_expires_at')
      .eq('customer_id', user.id).order('created_at', ascending: false).limit(100);
    return List<Map<String, dynamic>>.from(rows);
  }

  Future<List<Map<String, dynamic>>> getCompanyPayments({DateTime? from, DateTime? to, String? customerName}) async {
    final user = _db.auth.currentUser;
    if (user == null) throw Exception('Usuário não autenticado.');
    final company = await _db.from('companies').select('id').eq('owner_id', user.id).maybeSingle();
    if (company == null) throw Exception('Empresa não encontrada.');
    var query = _db.from('payments').select('id,status,amount_cents,company_amount_cents,plim_commission_cents,points_reward,offer_title_snapshot,customer_name_snapshot,created_at,paid_at')
      .eq('company_id', company['id']);
    if (from != null) query = query.gte('created_at', from.toUtc().toIso8601String());
    if (to != null) query = query.lte('created_at', DateTime(to.year,to.month,to.day,23,59,59).toUtc().toIso8601String());
    final rows = await query.order('created_at', ascending: false).limit(300);
    final list = List<Map<String, dynamic>>.from(rows);
    final filter = (customerName ?? '').trim().toLowerCase();
    if (filter.isEmpty) return list;
    return list.where((p) => (p['customer_name_snapshot'] ?? '').toString().toLowerCase().contains(filter)).toList();
  }
}
