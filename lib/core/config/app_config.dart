class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  // Número internacional sem +, espaços ou pontuação. Ex.: 5511999999999.
  static const stripePublishableKey = String.fromEnvironment('STRIPE_PUBLISHABLE_KEY');

  // Pagamento com cartão fica desativado enquanto o Plim operar somente pela web.
  // Altere para true quando o fluxo nativo Android/iOS estiver disponível e validado.
  static const bool cardPaymentsEnabled = false;

  static const supportWhatsappNumber = String.fromEnvironment(
    'SUPPORT_WHATSAPP',
  );

  static bool get isConfigured {
    return supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
  }
}

