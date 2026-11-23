import 'package:flutter_test/flutter_test.dart';
import 'package:meet_my_app_seller/models/seller_order.dart';

void main() {
  final json = {
    'id': 'o1',
    'order_number': 'MMP-000001',
    'source': 'manual',
    'status': 'accepted',
    'buyer_name': 'Rahim',
    'buyer_phone': '01711111111',
    'buyer_address': 'Tejgaon, Dhaka',
    'currency': 'BDT',
    'subtotal': '5000.00',
    'delivery_charge': '150.00',
    'discount': '50.00',
    'total': '5100.00',
    'ship_by': '2020-01-01',
    'created_at': '2026-11-23T10:00:00Z',
    'items': [
      {'product_name': 'Tape', 'quantity': 100, 'unit_price': '50.00', 'line_total': '5000.00', 'unit': 'Pieces [pcs]'},
    ],
  };

  test('parses money sent as strings and items', () {
    final o = SellerOrder.fromJson(json);
    expect(o.status, OrderStatus.accepted);
    expect(o.isManual, isTrue);
    expect(o.total, 5100);
    expect(o.money(o.total), '৳5,100');
    expect(o.items.single.shortUnit, 'pcs');
    expect(o.totalUnits, 100);
  });

  test('overdue only while accepted and past ship-by', () {
    expect(SellerOrder.fromJson(json).isOverdue, isTrue);
    expect(SellerOrder.fromJson({...json, 'status': 'shipped'}).isOverdue, isFalse);
  });

  test('status rules', () {
    expect(OrderStatus.fromApi('new'), OrderStatus.newOrder);
    expect(OrderStatus.fromApi('cancelled').isClosed, isTrue);
    expect(OrderStatus.shipped.canEditMoney, isFalse);
    expect(OrderStatus.shipped.canCancel, isTrue);
    expect(OrderStatus.delivered.canCancel, isFalse);
  });
}
