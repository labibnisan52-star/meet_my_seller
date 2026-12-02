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

  /// One of Bangladesh's 64 districts (buyers nearby see this store first).
  final String? district;

  final String? logoUrl;
  final String? coverUrl;
  final String? about;
  final int? yearEstablished;
  final List<String> mainCategories;

  /// Granted by an admin only; sellers cannot change it.
  final bool isVerified;

  /// Joined the platform.
  final DateTime? createdAt;

  /// All required business details are filled in (decided by the backend).
  final bool profileComplete;

  /// 0–100, share of profile fields filled in.
  final int profileCompleteness;

  // ── Settings ──
  /// Phone number visible on the public store page.
  final bool showPhone;

  /// Filled in when accepting an order that has no delivery charge.
  final double? defaultDeliveryCharge;

  /// Notification groups that are on: orders, messages, posts, network.
  final Map<String, bool> notificationPrefs;

  bool notificationOn(String group) => notificationPrefs[group] ?? true;

  const Seller({
    required this.id,
    required this.email,
    this.companyName,
    this.contactName,
    this.phone,
    this.businessType,
    this.address,
    this.district,
    this.logoUrl,
    this.coverUrl,
    this.about,
    this.yearEstablished,
    this.mainCategories = const [],
    this.isVerified = false,
    this.createdAt,
    this.profileComplete = false,
    this.profileCompleteness = 0,
    this.showPhone = true,
    this.defaultDeliveryCharge,
    this.notificationPrefs = const {},
  });

  /// Company name, or a placeholder while the profile is incomplete.
  String get displayName => companyName ?? 'Your Store';

  /// Up to two letters for avatar placeholders, e.g. "TechCorp BD" → "TB".
  String get initials {
    final words = (companyName ?? email).trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final letters = words.take(2).map((w) => w[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }

  /// Whole years since the business was established, or null if unknown.
  int? get yearsInBusiness {
    final year = yearEstablished;
    if (year == null) return null;
    final years = DateTime.now().year - year;
    return years < 0 ? 0 : years;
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
      district: json['district'] as String?,
      logoUrl: json['logo_url'] as String?,
      coverUrl: json['cover_url'] as String?,
      about: json['about'] as String?,
      yearEstablished: (json['year_established'] as num?)?.toInt(),
      mainCategories: List<String>.from(json['main_categories'] ?? const []),
      isVerified: json['is_verified'] as bool? ?? false,
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      profileComplete: json['profile_complete'] as bool? ?? false,
      profileCompleteness: (json['profile_completeness'] as num?)?.toInt() ?? 0,
      showPhone: json['show_phone'] as bool? ?? true,
      defaultDeliveryCharge: double.tryParse('${json['default_delivery_charge'] ?? ''}'),
      notificationPrefs: {
        for (final e in ((json['notification_prefs'] as Map?) ?? const {}).entries)
          if (e.value is bool) '${e.key}': e.value as bool,
      },
    );
  }
}
