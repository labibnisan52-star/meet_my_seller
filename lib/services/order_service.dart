import 'package:meet_my_app_seller/core/api/api_client.dart';
import 'package:meet_my_app_seller/models/incomplete_order.dart';
import 'package:meet_my_app_seller/models/seller_order.dart';

/// One line of a new manual order.
class NewOrderItem {
  final String productId;
  final String? variantId;
  final int quantity;

  const NewOrderItem({required this.productId, this.variantId, required this.quantity});

  Map<String, dynamic> toJson() => {
        'product_id': productId,
        'variant_id': ?variantId,
        'quantity': quantity,
      };
}

class OrderService {
  OrderService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<List<SellerOrder>> fetchOrders({
    OrderTab tab = OrderTab.all,
    String? search,
    int limit = 30,
    int offset = 0,
  }) async {
    final q = search?.trim();
    final body = await _client.get('/orders', query: {
      'limit': '$limit',
      'offset': '$offset',
      'status': ?tab.api,
      if (q != null && q.isNotEmpty) 'q': q,
    });
    return (body as List).map((e) => SellerOrder.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Orders per tab, keyed by [OrderTab.countKey].
  Future<Map<String, int>> fetchCounts() async {
    final body = await _client.get('/orders/counts') as Map<String, dynamic>;
    return body.map((k, v) => MapEntry(k, (v as num).toInt()));
  }

  /// Dashboard figures for [period] plus the latest orders.
  Future<OrderSummary> fetchSummary(DashboardPeriod period) async {
    final body = await _client.get('/orders/summary', query: period.query);
    return OrderSummary.fromJson(body as Map<String, dynamic>);
  }

  Future<SellerOrder> fetchOrder(String id) async {
    final body = await _client.get('/orders/$id');
    return SellerOrder.fromJson(body as Map<String, dynamic>);
  }

  /// A phone / WhatsApp deal. Starts accepted and takes stock immediately.
  Future<SellerOrder> createManualOrder({
    required String buyerName,
    required String buyerPhone,
    String? buyerCompany,
    required String buyerAddress,
    required List<NewOrderItem> items,
    double deliveryCharge = 0,
    double discount = 0,
    DateTime? shipBy,
    String? buyerNote,
    String? sellerNotes,
  }) async {
    final body = await _client.post('/orders', {
      'buyer': {
        'name': buyerName,
        'phone': buyerPhone,
        'company': buyerCompany,
        'address': buyerAddress,
      },
      'items': [for (final i in items) i.toJson()],
      'delivery_charge': deliveryCharge.toStringAsFixed(2),
      'discount': discount.toStringAsFixed(2),
      'ship_by': shipBy == null ? null : _date(shipBy),
      'buyer_note': buyerNote,
      'seller_notes': sellerNotes,
    });
    return SellerOrder.fromJson(body as Map<String, dynamic>);
  }

  Future<SellerOrder> updateOrder(
    String id, {
    String? sellerNotes,
    double? deliveryCharge,
    double? discount,
  }) async {
    final body = await _client.patch('/orders/$id', {
      'seller_notes': ?sellerNotes,
      if (deliveryCharge != null) 'delivery_charge': deliveryCharge.toStringAsFixed(2),
      if (discount != null) 'discount': discount.toStringAsFixed(2),
    });
    return SellerOrder.fromJson(body as Map<String, dynamic>);
  }

  Future<SellerOrder> accept(String id, {DateTime? shipBy}) =>
      _action(id, 'accept', {'ship_by': shipBy == null ? null : _date(shipBy)});

  Future<SellerOrder> reject(String id, String reason) => _action(id, 'reject', {'reason': reason});

  Future<SellerOrder> ship(String id, {String? courier, String? trackingNumber}) =>
      _action(id, 'ship', {'courier': courier, 'tracking_number': trackingNumber});

  Future<SellerOrder> markDelivered(String id) => _action(id, 'deliver', null);

  Future<SellerOrder> cancel(String id, String reason) => _action(id, 'cancel', {'reason': reason});

  Future<SellerOrder> _action(String id, String action, Map<String, dynamic>? body) async {
    final res = await _client.post('/orders/$id/$action', body ?? const {});
    return SellerOrder.fromJson(res as Map<String, dynamic>);
  }

  /// Buyers who started a checkout but didn't place the order.
  Future<IncompletePage> fetchIncomplete({int limit = 30, int offset = 0}) async {
    final body = await _client.get('/checkouts', query: {'limit': '$limit', 'offset': '$offset'})
        as Map<String, dynamic>;
    return IncompletePage(
      (body['total'] as num?)?.toInt() ?? 0,
      ((body['items'] as List?) ?? const [])
          .map((e) => IncompleteOrder.fromJson(e as Map<String, dynamic>))
          .toList(),
      newCount: (body['new'] as num?)?.toInt() ?? 0,
    );
  }

  /// The seller opened the list: clears the "new" count.
  Future<void> markIncompleteSeen() => _client.post('/checkouts/seen', const {});

  Future<void> dismissIncomplete(String id) => _client.post('/checkouts/$id/dismiss', const {});
}
