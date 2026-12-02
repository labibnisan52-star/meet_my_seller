import 'package:intl/intl.dart';

class ProductPriceTier {
  final String? id;
  final int minQty;
  final int? maxQty;
  final double price;
  final int position;

  const ProductPriceTier({
    this.id,
    required this.minQty,
    this.maxQty,
    required this.price,
    this.position = 0,
  });

  factory ProductPriceTier.fromJson(Map<String, dynamic> j) {
    return ProductPriceTier(
      id: j['id']?.toString(),
      minQty: (j['min_qty'] as num?)?.toInt() ?? 1,
      maxQty: (j['max_qty'] as num?)?.toInt(),
      price: (j['price'] as num?)?.toDouble() ?? 0.0,
      position: (j['position'] as num?)?.toInt() ?? 0,
    );
  }

  String quantityLabel(String shortUnit) {
    if (maxQty == null) {
      return '$minQty+ $shortUnit';
    }
    return '$minQty–$maxQty $shortUnit';
  }
}

class ProductVariantModel {
  final String? id;
  final Map<String, String> attributes;
  final String? imageUrl;

  /// Null when the seller doesn't track stock.
  int? stock;
  double price;
  bool isDefault;
  bool isActive;
  final int position;

  ProductVariantModel({
    this.id,
    required this.attributes,
    this.imageUrl,
    required this.stock,
    required this.price,
    this.isDefault = false,
    bool? isActive,
    this.position = 0,
  }) : isActive = isActive ?? (stock == null || stock > 0);

  factory ProductVariantModel.fromJson(Map<String, dynamic> j) {
    final rawAttrs = j['attributes'];
    final attrs = <String, String>{};
    if (rawAttrs is Map) {
      rawAttrs.forEach((k, v) {
        if (k != null && v != null) {
          attrs[k.toString()] = v.toString();
        }
      });
    }
    final stockVal = (j['stock'] as num?)?.toInt();
    final activeVal = j['is_active'] as bool?;
    return ProductVariantModel(
      id: j['id']?.toString(),
      attributes: attrs,
      imageUrl: j['image_url'] as String?,
      stock: stockVal,
      price: (j['price'] as num?)?.toDouble() ?? 0.0,
      isDefault: (j['is_default'] as bool?) ?? false,
      isActive: activeVal ?? (stockVal == null || stockVal > 0),
      position: (j['position'] as num?)?.toInt() ?? 0,
    );
  }

  String labelForTypes(List<String> variationTypes) {
    if (variationTypes.isNotEmpty) {
      final parts = <String>[];
      for (final t in variationTypes) {
        final v = attributes[t];
        if (v != null && v.isNotEmpty) parts.add(v);
      }
      if (parts.isNotEmpty) return parts.join(' / ');
    }
    return attributes.values.join(' / ');
  }
}

class ProductDetailModel {
  final String id;
  final String name;
  final String? description;
  final String? category;
  final List<String> keywords;
  final List<String> imageUrls;
  final int moq;
  final String unit;
  final String currency;
  final bool sampleEnabled;
  final double? samplePrice;
  final bool sampleAvailable;
  /// `active` (visible to buyers) or `inactive` (hidden).
  final String status;
  final DateTime? createdAt;

  /// Stock for products without variations (variants carry their own).
  final int? stock;
  final String? sellerId;
  final String? sellerName;
  final String? sellerLogoUrl;
  final bool sellerVerified;
  final List<String> variationTypes;
  final List<ProductPriceTier> priceTiers;
  final List<ProductVariantModel> variants;

  const ProductDetailModel({
    required this.id,
    required this.name,
    this.description,
    this.category,
    required this.keywords,
    required this.imageUrls,
    required this.moq,
    required this.unit,
    required this.currency,
    required this.sampleEnabled,
    this.samplePrice,
    required this.sampleAvailable,
    required this.status,
    this.createdAt,
    this.stock,
    this.sellerId,
    this.sellerName,
    this.sellerLogoUrl,
    this.sellerVerified = false,
    required this.variationTypes,
    required this.priceTiers,
    required this.variants,
  });

  factory ProductDetailModel.fromJson(Map<String, dynamic> j) {
    final rawTiers = (j['price_tiers'] as List?) ?? const [];
    final tiers = rawTiers
        .whereType<Map<String, dynamic>>()
        .map(ProductPriceTier.fromJson)
        .toList()
      ..sort((a, b) => a.position.compareTo(b.position));

    final rawVariants = (j['variants'] as List?) ?? const [];
    final variants = rawVariants
        .whereType<Map<String, dynamic>>()
        .map(ProductVariantModel.fromJson)
        .toList()
      ..sort((a, b) => a.position.compareTo(b.position));

    final rawVarTypes = j['variation_types'];
    List<String> varTypes = [];
    if (rawVarTypes is List) {
      varTypes = rawVarTypes.map((e) => e.toString()).toList();
    }
    if (varTypes.isEmpty && variants.isNotEmpty) {
      varTypes = variants.first.attributes.keys.toList();
    }

    DateTime? parsedDate;
    final createdStr = j['created_at']?.toString();
    if (createdStr != null && createdStr.isNotEmpty) {
      parsedDate = DateTime.tryParse(createdStr);
    }

    return ProductDetailModel(
      id: (j['id'] ?? '').toString(),
      name: (j['name'] ?? '') as String,
      description: j['description'] as String?,
      category: j['category'] as String?,
      keywords: List<String>.from(j['keywords'] ?? const []),
      imageUrls: List<String>.from(j['image_urls'] ?? const []),
      moq: (j['moq'] as num?)?.toInt() ?? 1,
      unit: (j['unit'] ?? 'Pieces [pcs]') as String,
      currency: (j['currency'] ?? 'BDT') as String,
      sampleEnabled: (j['sample_enabled'] as bool?) ?? false,
      samplePrice: (j['sample_price'] as num?)?.toDouble(),
      sampleAvailable: (j['sample_available'] as bool?) ?? false,
      status: (j['status'] ?? 'active') as String,
      createdAt: parsedDate,
      stock: (j['stock'] as num?)?.toInt(),
      sellerId: j['seller_id'] as String?,
      sellerName: j['seller'] is Map ? (j['seller'] as Map)['company_name'] as String? : null,
      sellerLogoUrl: j['seller'] is Map ? (j['seller'] as Map)['logo_url'] as String? : null,
      sellerVerified: j['seller'] is Map && (j['seller'] as Map)['is_verified'] == true,
      variationTypes: varTypes,
      priceTiers: tiers,
      variants: variants,
    );
  }

  bool get isActive => status == 'active';

  String get currencySymbol {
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

  String get shortUnit {
    final match = RegExp(r'\[(.*?)\]').firstMatch(unit);
    if (match != null && match.group(1)!.trim().isNotEmpty) {
      return match.group(1)!.trim();
    }
    final lower = unit.toLowerCase();
    if (lower.contains('piece') || lower.contains('pcs')) return 'pcs';
    if (lower.contains('pair')) return 'pairs';
    if (lower.contains('kg')) return 'kg';
    if (lower.contains('set')) return 'sets';
    if (lower.contains('box')) return 'boxes';
    return unit.split(' ').first.toLowerCase();
  }

  String formatAmount(double amount) {
    final isWhole = amount == amount.roundToDouble();
    final fmt = NumberFormat(isWhole ? '#,##0' : '#,##0.##');
    return '$currencySymbol${fmt.format(amount)}';
  }

  double? get minPrice {
    final prices = <double>[
      ...priceTiers.map((t) => t.price),
      ...variants.where((v) => v.isActive).map((v) => v.price),
    ];
    if (prices.isEmpty) return null;
    return prices.reduce((a, b) => a < b ? a : b);
  }

  double? get maxPrice {
    final prices = <double>[
      ...priceTiers.map((t) => t.price),
      ...variants.where((v) => v.isActive).map((v) => v.price),
    ];
    if (prices.isEmpty) return null;
    return prices.reduce((a, b) => a > b ? a : b);
  }

  String get shortDisplayId {
    if (id.isEmpty) return '#PR-0000';
    final clean = id.replaceAll('-', '').toUpperCase();
    final digits = clean.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length >= 4) {
      return '#PR-${digits.substring(0, 4)}';
    }
    final suffix = clean.length >= 4 ? clean.substring(0, 4) : clean;
    return '#PR-$suffix';
  }
}

