import 'package:flutter_test/flutter_test.dart';
import 'package:meet_my_app_seller/models/incomplete_order.dart';

void main() {
  Map<String, dynamic> base() => {
        'id': 'c1',
        'buyer_email': 'buyer@example.com',
        'currency': 'BDT',
        'subtotal': '45000.00',
        'created_at': '2026-11-23T04:00:00Z',
        'updated_at': '2026-11-23T05:00:00Z',
        'items': [
          {'product_name': 'Cotton T-shirt', 'variant_label': 'Red / M', 'quantity': 100, 'unit_price': '450.00', 'line_total': '45000.00'},
          {'product_name': 'Cap', 'quantity': 50, 'unit_price': '0', 'line_total': '0'},
        ],
      };

  test('falls back to email when buyer gave no name', () {
    final c = IncompleteOrder.fromJson(base());
    expect(c.buyerLabel, 'buyer@example.com');
    expect(c.value, '৳45,000');
    expect(c.itemsSummary, 'Cotton T-shirt (Red / M) × 100  +1 more');
  });

  test('uses name and company when given', () {
    final c = IncompleteOrder.fromJson({...base(), 'buyer_name': 'Rahim', 'buyer_company': 'RK Traders'});
    expect(c.buyerLabel, 'Rahim · RK Traders');
  });
}
