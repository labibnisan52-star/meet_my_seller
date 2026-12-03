/// A buyer's request for quotation, shown to every seller.
class Rfq {
  final String id;
  final String? buyerName;
  final String category;
  final String productName;
  final String? imageUrl;
  final int quantity;
  final double targetPrice;
  final DateTime? createdAt;

  const Rfq({
    required this.id,
    required this.buyerName,
    required this.category,
    required this.productName,
    required this.imageUrl,
    required this.quantity,
    required this.targetPrice,
    required this.createdAt,
  });

  double get targetTotal => targetPrice * quantity;

  factory Rfq.fromJson(Map<String, dynamic> j) {
    String? clean(dynamic v) => (v is String && v.trim().isNotEmpty) ? v.trim() : null;
    return Rfq(
      id: '${j['id']}',
      buyerName: clean(j['buyer_name']),
      category: clean(j['category']) ?? '',
      productName: clean(j['product_name']) ?? '',
      imageUrl: clean(j['image_url']),
      quantity: (j['quantity'] as num?)?.toInt() ?? 0,
      targetPrice: (j['target_price'] as num?)?.toDouble() ?? 0,
      createdAt: DateTime.tryParse('${j['created_at']}')?.toLocal(),
    );
  }
}

/// Open RFQs plus the categories this seller sells (to mark matches).
class RfqPage {
  final List<String> categories;
  final List<Rfq> items;

  /// When the seller last opened the RFQ screen; RFQs after it are new.
  final DateTime? seenAt;
  const RfqPage(this.categories, this.items, {this.seenAt});

  bool isNew(Rfq r) => seenAt == null || (r.createdAt != null && r.createdAt!.isAfter(seenAt!));

  factory RfqPage.fromJson(Map<String, dynamic> j) => RfqPage(
        ((j['categories'] as List?) ?? const []).map((e) => '$e').toList(),
        ((j['items'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => Rfq.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
        seenAt: DateTime.tryParse('${j['seen_at']}')?.toLocal(),
      );
}
