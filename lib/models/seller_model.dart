/// The signed-in seller's business profile (`GET /me`).
class Seller {
  final String id;
  final String email;
  /// Null until the seller completes their profile.
  final String? companyName;
  final String? contactName;
  final String? phone;
  final String? businessType;
  final String? address;
  final String? logoUrl;
  final DateTime? createdAt;

  const Seller({
    required this.id,
    required this.email,
    this.companyName,
    this.contactName,
    this.phone,
    this.businessType,
    this.address,
    this.logoUrl,
    this.createdAt,
    this.profileComplete = false,
  });

  /// Whether all required business details are filled in (decided by the backend).
  final bool profileComplete;

  /// Company name, or a placeholder while the profile is incomplete.
  String get displayName => companyName ?? 'Your Store';

  /// Up to two letters for avatar placeholders, e.g. "TechCorp BD" → "TB".
  String get initials {
    final words = (companyName ?? email).trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final letters = words.take(2).map((w) => w[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }

  factory Seller.fromJson(Map<String, dynamic> json) {
    return Seller(
      id: json['id'] as String,
      email: json['email'] as String? ?? '',
      companyName: json['company_name'] as String?,
      contactName: json['contact_name'] as String?,
      phone: json['phone'] as String?,
      businessType: json['business_type'] as String?,
      address: json['address'] as String?,
      logoUrl: json['logo_url'] as String?,
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      profileComplete: json['profile_complete'] as bool? ?? false,
    );
  }
}
