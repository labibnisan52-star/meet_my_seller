import 'package:meet_my_app_seller/models/seller_order.dart';

/// A buyer started a checkout in the buyer app but never placed the order.
class IncompleteOrder {
  final String id;
  final String? buyerEmail;
  final String? buyerName;
  final String? buyerPhone;
  final String? buyerCompany;
  final List<SellerOrderItem> items;
  final String currency;
  final double subtotal;
  final DateTime createdAt;

  /// Last time the buyer touched the checkout.
  final DateTime updatedAt;

  /// Not seen in the Incomplete orders list yet.
  final bool isNew;

  const IncompleteOrder({
    required this.id,
    this.buyerEmail,
    this.buyerName,
    this.buyerPhone,
    this.buyerCompany,
    required this.items,
    required this.currency,
    required this.subtotal,
    required this.createdAt,
    required this.updatedAt,
    this.isNew = false,
  });

  /// Best available way to name the buyer.
  String get buyerLabel {
    final parts = [buyerName, buyerCompany].whereType<String>().where((s) => s.trim().isNotEmpty);
    if (parts.isNotEmpty) return parts.join(' · ');
    return buyerEmail ?? 'Unknown buyer';
  }

  String get itemsSummary {
    if (items.isEmpty) return '';
    final first = items.first;
    final name = first.variantLabel == null ? first.productName : '${first.productName} (${first.variantLabel})';
    final more = items.length - 1;
    return '$name × ${first.quantity}${more > 0 ? '  +$more more' : ''}';
  }

  String get value => formatMoney(subtotal, currency);

  factory IncompleteOrder.fromJson(Map<String, dynamic> j) {
    final currency = j['currency'] as String? ?? 'BDT';
    DateTime date(dynamic v) => (v is String ? DateTime.tryParse(v)?.toLocal() : null) ?? DateTime.now();
    return IncompleteOrder(
      id: j['id'] as String,
      buyerEmail: j['buyer_email'] as String?,
      buyerName: j['buyer_name'] as String?,
      buyerPhone: j['buyer_phone'] as String?,
      buyerCompany: j['buyer_company'] as String?,
      items: ((j['items'] as List?) ?? const [])
          .map((e) => SellerOrderItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      currency: currency,
      subtotal: double.tryParse('${j['subtotal']}') ?? 0,
      createdAt: date(j['created_at']),
      updatedAt: date(j['updated_at']),
      isNew: j['seen_at'] == null,
    );
  }
}

class IncompletePage {
  final int total;
  final List<IncompleteOrder> items;

  /// How many the seller hasn't seen yet.
  final int newCount;
  const IncompletePage(this.total, this.items, {this.newCount = 0});
}
