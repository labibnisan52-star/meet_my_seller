/// Support contacts and legal links shown in Settings → Help.
/// Each item appears only once its value is filled in (here, or with
/// --dart-define at build time).
abstract final class AppInfo {
  /// e.g. support@meetmyproduct.com
  static const supportEmail = String.fromEnvironment('SUPPORT_EMAIL', defaultValue: '');

  /// WhatsApp number with country code, digits only, e.g. 8801XXXXXXXXX
  static const supportWhatsApp = String.fromEnvironment('SUPPORT_WHATSAPP', defaultValue: '');

  /// Public web pages.
  static const termsUrl = String.fromEnvironment('TERMS_URL', defaultValue: '');
  static const privacyUrl = String.fromEnvironment('PRIVACY_URL', defaultValue: '');

  /// The buyer website; shared product links open there.
  static const buyerWebUrl = String.fromEnvironment('BUYER_WEB_URL', defaultValue: 'https://meet-my-buyer.vercel.app');
}
