import 'package:intl/intl.dart';

/// A product as shown in lists (`GET /products/mine`).
class ProductSummary {
  final String id;
  final String name;
  final String? category;
  final String currency;
  final int moq;
  final String unit;
  final List<String> imageUrls;

  /// `active` (visible to buyers) or `inactive` (hidden).
  final String status;
  final double? priceMin;
  final double? priceMax;

  /// Sum of variant stock, or the product's own stock when it has no
  /// variations. Null when the seller never entered stock.
  final int? totalStock;
  final int variantCount;
  final DateTime? createdAt;

  /// The store (marketplace lists only).
  final String? sellerId;
  final String? sellerName;
  final String? sellerLogoUrl;
  final bool sellerVerified;

  const ProductSummary({
    required this.id,
    required this.name,
    required this.category,
    required this.currency,
    required this.moq,
    required this.unit,
    required this.imageUrls,
    required this.status,
    required this.priceMin,
    required this.priceMax,
    this.totalStock,
    this.variantCount = 0,
    this.createdAt,
    this.sellerId,
    this.sellerName,
    this.sellerLogoUrl,
    this.sellerVerified = false,
  });

  factory ProductSummary.fromJson(Map<String, dynamic> j) {
    final seller = j['seller'] is Map ? Map<String, dynamic>.from(j['seller'] as Map) : const <String, dynamic>{};
    return ProductSummary(
      sellerId: (j['seller_id'] ?? seller['id']) as String?,
      sellerName: seller['company_name'] as String?,
      sellerLogoUrl: seller['logo_url'] as String?,
      sellerVerified: seller['is_verified'] == true,
      id: j['id'] as String,
      name: (j['name'] ?? '') as String,
      category: j['category'] as String?,
      currency: (j['currency'] ?? 'BDT') as String,
      moq: (j['moq'] as num?)?.toInt() ?? 1,
      unit: (j['unit'] ?? '') as String,
      imageUrls: List<String>.from(j['image_urls'] ?? const []),
      status: (j['status'] ?? 'active') as String,
      priceMin: (j['price_min'] as num?)?.toDouble(),
      priceMax: (j['price_max'] as num?)?.toDouble(),
      totalStock: (j['total_stock'] as num?)?.toInt(),
      variantCount: (j['variant_count'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(j['created_at'] as String? ?? ''),
    );
  }

  bool get isActive => status == 'active';

  bool get isOutOfStock => totalStock == 0;

  ProductSummary copyWith({String? status}) => ProductSummary(
        id: id,
        name: name,
        category: category,
        currency: currency,
        moq: moq,
        unit: unit,
        imageUrls: imageUrls,
        status: status ?? this.status,
        priceMin: priceMin,
        priceMax: priceMax,
        totalStock: totalStock,
        variantCount: variantCount,
        createdAt: createdAt,
      );

  /// "৳400 – ৳500", "৳450", or "—" when no price tiers exist.
  String get priceRangeText {
    final min = priceMin;
    if (min == null) return '—';
    final max = priceMax;
    if (max == null || max == min) return formatPrice(min);
    return '${formatPrice(min)} – ${formatPrice(max)}';
  }

  String formatPrice(double v) =>
      '$symbol${NumberFormat(v % 1 == 0 ? '#,##0' : '#,##0.00').format(v)}';

  String? get coverUrl => imageUrls.isEmpty ? null : imageUrls.first;

  /// "pcs" from "Pieces [pcs]".
  String get shortUnit {
    final match = RegExp(r'\[(.*?)\]').firstMatch(unit);
    final inside = match?.group(1)?.trim();
    return (inside == null || inside.isEmpty) ? unit : inside;
  }

  String get symbol {
    switch (currency) {
      case 'USD':
        return '\$';
      case 'EUR':
        return '€';
      case 'GBP':
        return '£';
      default:
        return '৳';
    }
  }
}
