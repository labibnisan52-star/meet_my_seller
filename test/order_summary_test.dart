import 'package:flutter_test/flutter_test.dart';
import 'package:meet_my_app_seller/models/seller_order.dart';

void main() {
  test('parses dashboard summary', () {
    final s = OrderSummary.fromJson({
      'range': '7d',
      'orders_received': 4,
      'order_value': [
        {'currency': 'BDT', 'amount': '12500.00'},
        {'currency': 'USD', 'amount': '40.50'},
      ],
      'delivered': 1,
      'delivered_value': [],
      'cancelled': 2,
      'new': 1,
      'to_ship': 2,
      'overdue': 1,
      'in_transit': 0,
      'recent': [
        {
          'id': 'a',
          'order_number': 'MMP-000001',
          'status': 'new',
          'buyer_name': 'Rahim',
          'currency': 'BDT',
          'total': '100.00',
          'created_at': '2026-11-23T05:00:00Z',
          'items': [],
        },
      ],
    });
    expect(s.range, SummaryRange.week);
    expect(formatAmounts(s.orderValue), '৳12,500 + \$40.50');
    expect(formatAmounts(s.deliveredValue), '৳0');
    expect(s.needsAction, isTrue);
    expect(s.recent.single.orderNumber, 'MMP-000001');
  });

  test('cancelled_by is read', () {
    final o = SellerOrder.fromJson({
      'id': 'b',
      'status': 'cancelled',
      'cancelled_by': 'buyer',
      'buyer_name': 'X',
      'total': '0',
      'items': [],
    });
    expect(o.cancelledBy, 'buyer');
    expect(o.status.isClosed, isTrue);
  });
}
