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

  test('period labels and query', () {
    final now = DateTime(2026, 11, 28, 15);
    expect(DashboardPeriod.thisMonth(now).label, '1 – 28 Nov 2026');
    expect(DashboardPeriod.thisMonth(now).query, {'date_from': '2026-11-01', 'date_to': '2026-11-28'});
    expect(DashboardPeriod.today(now).label, '28 Nov 2026');
    expect(DashboardPeriod.custom(DateTime(2026, 11, 3), DateTime(2026, 10, 28)).label, '28 Oct – 3 Nov 2026');
    expect(DashboardPeriod.custom(DateTime(2025, 12, 20), DateTime(2026, 1, 3)).label, '20 Dec 2025 – 3 Jan 2026');
  });
}
