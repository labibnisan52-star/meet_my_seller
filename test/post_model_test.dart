import 'package:flutter_test/flutter_test.dart';
import 'package:meet_my_app_seller/models/post.dart';

void main() {
  group('timeAgo', () {
    final now = DateTime(2026, 11, 23, 12);
    test('recent', () {
      expect(timeAgo(now.subtract(const Duration(seconds: 20)), now: now), 'just now');
      expect(timeAgo(now.subtract(const Duration(minutes: 5)), now: now), '5m');
      expect(timeAgo(now.subtract(const Duration(hours: 3)), now: now), '3h');
      expect(timeAgo(now.subtract(const Duration(days: 2)), now: now), '2d');
    });
    test('older shows a date, with year only when different', () {
      expect(timeAgo(DateTime(2026, 10, 12), now: now), '12 Oct');
      expect(timeAgo(DateTime(2025, 10, 12), now: now), '12 Oct 2025');
    });
  });

  test('Post.fromJson reads the API shape', () {
    final post = Post.fromJson({
      'id': 'p1',
      'seller_id': 's1',
      'body': 'New stock',
      'image_urls': ['https://x/a.jpg'],
      'created_at': '2026-11-23T10:00:00Z',
      'seller': {'id': 's1', 'company_name': 'Acme Traders', 'is_verified': true},
      'products': [
        {'id': 'pr1', 'name': 'Tape', 'currency': 'BDT', 'moq': 10, 'unit': 'Pieces [pcs]', 'price_min': 40, 'price_max': 50},
      ],
      'interested_count': 3,
      'comment_count': 1,
      'is_interested': true,
      'is_mine': false,
    });
    expect(post.author.name, 'Acme Traders');
    expect(post.author.initials, 'AT');
    expect(post.author.isVerified, isTrue);
    expect(post.products.single.priceRangeText, '৳40 – ৳50');
    expect(post.copyWith(interestedCount: 4).interestedCount, 4);
    expect(post.copyWith(interestedCount: 4).isInterested, isTrue);
  });
}
