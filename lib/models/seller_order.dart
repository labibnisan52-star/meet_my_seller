import 'package:intl/intl.dart';

enum OrderStatus {
  newOrder('new', 'New'),
  accepted('accepted', 'Accepted'),
  shipped('shipped', 'Shipped'),
  delivered('delivered', 'Delivered'),
  rejected('rejected', 'Rejected'),
  cancelled('cancelled', 'Cancelled');

  const OrderStatus(this.api, this.label);

  final String api;
  final String label;

  static OrderStatus fromApi(String? value) =>
      OrderStatus.values.firstWhere((s) => s.api == value, orElse: () => OrderStatus.newOrder);

  bool get isClosed => this == rejected || this == cancelled;
  bool get canEditMoney => this == newOrder || this == accepted;
  bool get canCancel => this == newOrder || this == accepted || this == shipped;
}

/// The list tabs. "closed" covers rejected + cancelled.
enum OrderTab {
  all(null, 'All'),
  newOrders('new', 'New'),
  accepted('accepted', 'Accepted'),
  shipped('shipped', 'Shipped'),
  delivered('delivered', 'Delivered'),
  closed('closed', 'Cancelled');

  const OrderTab(this.api, this.label);

  final String? api;
  final String label;

  String get countKey => api ?? 'all';
}

String currencySymbol(String currency) => switch (currency) {
      'USD' => '\$',
      'EUR' => '€',
      'GBP' => '£',
      _ => '৳',
    };

String formatMoney(num amount, String currency) {
  final fmt = NumberFormat(amount % 1 == 0 ? '#,##0' : '#,##0.00');
  return '${currencySymbol(currency)}${fmt.format(amount)}';
}

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
DateTime? _date(dynamic v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

class SellerOrderItem {
  final String? productId;
  final String productName;
  final String? variantLabel;
  final String? imageUrl;
  final String? unit;
  final int quantity;
  final double unitPrice;
  final double lineTotal;

  const SellerOrderItem({
    this.productId,
    required this.productName,
    this.variantLabel,
    this.imageUrl,
    this.unit,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
  });

  /// "pcs" from "Pieces [pcs]".
  String get shortUnit {
    final u = unit ?? '';
    final inside = RegExp(r'\[(.*?)\]').firstMatch(u)?.group(1)?.trim();
    return (inside == null || inside.isEmpty) ? u : inside;
  }

  factory SellerOrderItem.fromJson(Map<String, dynamic> j) => SellerOrderItem(
        productId: j['product_id'] as String?,
        productName: j['product_name'] as String? ?? '',
        variantLabel: j['variant_label'] as String?,
        imageUrl: j['image_url'] as String?,
        unit: j['unit'] as String?,
        quantity: (j['quantity'] as num?)?.toInt() ?? 0,
        unitPrice: _num(j['unit_price']),
        lineTotal: _num(j['line_total']),
      );
}

class SellerOrder {
  final String id;
  final String orderNumber;

  /// `buyer_app` or `manual`.
  final String source;
  final OrderStatus status;

  final String buyerName;
  final String? buyerPhone;
  final String? buyerCompany;
  final String? buyerAddress;
  final String? buyerNote;

  final String currency;
  final double subtotal;
  final double deliveryCharge;
  final double discount;
  final double total;

  final DateTime? shipBy;
  final String? courier;
  final String? trackingNumber;
  final String? rejectReason;
  final String? cancelReason;
  /// 'seller' or 'buyer'.
  final String? cancelledBy;
  final String? sellerNotes;

  final DateTime createdAt;
  final DateTime? acceptedAt;
  final DateTime? shippedAt;
  final DateTime? deliveredAt;
  final DateTime? rejectedAt;
  final DateTime? cancelledAt;

  final List<SellerOrderItem> items;

  const SellerOrder({
    required this.id,
    required this.orderNumber,
    required this.source,
    required this.status,
    required this.buyerName,
    this.buyerPhone,
    this.buyerCompany,
    this.buyerAddress,
    this.buyerNote,
    required this.currency,
    this.subtotal = 0,
    this.deliveryCharge = 0,
    this.discount = 0,
    required this.total,
    this.shipBy,
    this.courier,
    this.trackingNumber,
    this.rejectReason,
    this.cancelReason,
    this.cancelledBy,
    this.sellerNotes,
    required this.createdAt,
    this.acceptedAt,
    this.shippedAt,
    this.deliveredAt,
    this.rejectedAt,
    this.cancelledAt,
    required this.items,
  });

  bool get isManual => source == 'manual';
  String money(num amount) => formatMoney(amount, currency);

  int get totalUnits => items.fold(0, (sum, i) => sum + i.quantity);

  /// Ship-by date has passed while the order still isn't shipped.
  bool get isOverdue {
    final d = shipBy;
    if (d == null || status != OrderStatus.accepted) return false;
    final today = DateTime.now();
    return DateTime(d.year, d.month, d.day).isBefore(DateTime(today.year, today.month, today.day));
  }

  factory SellerOrder.fromJson(Map<String, dynamic> j) => SellerOrder(
        id: j['id'] as String,
        orderNumber: j['order_number'] as String? ?? '',
        source: j['source'] as String? ?? 'manual',
        status: OrderStatus.fromApi(j['status'] as String?),
        buyerName: j['buyer_name'] as String? ?? '',
        buyerPhone: j['buyer_phone'] as String?,
        buyerCompany: j['buyer_company'] as String?,
        buyerAddress: j['buyer_address'] as String?,
        buyerNote: j['buyer_note'] as String?,
        currency: j['currency'] as String? ?? 'BDT',
        subtotal: _num(j['subtotal']),
        deliveryCharge: _num(j['delivery_charge']),
        discount: _num(j['discount']),
        total: _num(j['total']),
        shipBy: _date(j['ship_by']),
        courier: j['courier'] as String?,
        trackingNumber: j['tracking_number'] as String?,
        rejectReason: j['reject_reason'] as String?,
        cancelReason: j['cancel_reason'] as String?,
        cancelledBy: j['cancelled_by'] as String?,
        sellerNotes: j['seller_notes'] as String?,
        createdAt: _date(j['created_at']) ?? DateTime.now(),
        acceptedAt: _date(j['accepted_at']),
        shippedAt: _date(j['shipped_at']),
        deliveredAt: _date(j['delivered_at']),
        rejectedAt: _date(j['rejected_at']),
        cancelledAt: _date(j['cancelled_at']),
        items: ((j['items'] as List?) ?? const [])
            .map((e) => SellerOrderItem.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

enum PeriodKind { today, month, day, custom }

/// Dashboard period: a run of whole days, both ends included.
class DashboardPeriod {
  final PeriodKind kind;
  final DateTime from;
  final DateTime to;

  const DashboardPeriod._(this.kind, this.from, this.to);

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  factory DashboardPeriod.today([DateTime? now]) {
    final d = _day(now ?? DateTime.now());
    return DashboardPeriod._(PeriodKind.today, d, d);
  }

  /// From the 1st of this month to today.
  factory DashboardPeriod.thisMonth([DateTime? now]) {
    final d = _day(now ?? DateTime.now());
    return DashboardPeriod._(PeriodKind.month, DateTime(d.year, d.month), d);
  }

  factory DashboardPeriod.day(DateTime day) => DashboardPeriod._(PeriodKind.day, _day(day), _day(day));

  factory DashboardPeriod.custom(DateTime from, DateTime to) {
    final a = _day(from), b = _day(to);
    return b.isBefore(a) ? DashboardPeriod._(PeriodKind.custom, b, a) : DashboardPeriod._(PeriodKind.custom, a, b);
  }

  static String _ymd(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  Map<String, String> get query => {'date_from': _ymd(from), 'date_to': _ymd(to)};

  /// "28 Nov 2026", "1 – 28 Nov 2026", "28 Oct – 3 Nov 2026", "20 Dec 2025 – 3 Jan 2026".
  String get label {
    if (from == to) return DateFormat('d MMM yyyy').format(from);
    if (from.year != to.year) {
      return '${DateFormat('d MMM yyyy').format(from)} – ${DateFormat('d MMM yyyy').format(to)}';
    }
    if (from.month != to.month) {
      return '${DateFormat('d MMM').format(from)} – ${DateFormat('d MMM yyyy').format(to)}';
    }
    return '${from.day} – ${DateFormat('d MMM yyyy').format(to)}';
  }
}

class MoneyAmount {
  final String currency;
  final double amount;
  const MoneyAmount(this.currency, this.amount);

  @override
  String toString() => formatMoney(amount, currency);
}

/// Totals per currency, largest first, e.g. "৳12,500 + \$40". Zero in BDT when empty.
String formatAmounts(List<MoneyAmount> amounts) =>
    amounts.isEmpty ? formatMoney(0, 'BDT') : amounts.join(' + ');

class OrderSummary {
  final int ordersReceived;
  final List<MoneyAmount> orderValue;
  final int delivered;
  final List<MoneyAmount> deliveredValue;
  final int cancelled;

  // Current, whatever the range.
  final int newOrders;
  final int toShip;
  final int overdue;
  final int inTransit;

  final List<SellerOrder> recent;

  const OrderSummary({
    required this.ordersReceived,
    required this.orderValue,
    required this.delivered,
    required this.deliveredValue,
    required this.cancelled,
    required this.newOrders,
    required this.toShip,
    required this.overdue,
    required this.inTransit,
    required this.recent,
  });

  bool get needsAction => newOrders + toShip + inTransit > 0;

  static List<MoneyAmount> _amounts(dynamic v) => ((v as List?) ?? const [])
      .map((e) => MoneyAmount(e['currency'] as String? ?? 'BDT', _num(e['amount'])))
      .toList();

  factory OrderSummary.fromJson(Map<String, dynamic> j) => OrderSummary(
        ordersReceived: (j['orders_received'] as num?)?.toInt() ?? 0,
        orderValue: _amounts(j['order_value']),
        delivered: (j['delivered'] as num?)?.toInt() ?? 0,
        deliveredValue: _amounts(j['delivered_value']),
        cancelled: (j['cancelled'] as num?)?.toInt() ?? 0,
        newOrders: (j['new'] as num?)?.toInt() ?? 0,
        toShip: (j['to_ship'] as num?)?.toInt() ?? 0,
        overdue: (j['overdue'] as num?)?.toInt() ?? 0,
        inTransit: (j['in_transit'] as num?)?.toInt() ?? 0,
        recent: ((j['recent'] as List?) ?? const [])
            .map((e) => SellerOrder.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
