import 'package:meet_my_app_seller/core/api/api_client.dart';
import 'package:meet_my_app_seller/models/rfq.dart';

/// Buyers' open RFQs (/seller/rfqs).
class RfqService {
  RfqService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  Future<RfqPage> list({int limit = 30, int offset = 0}) async {
    final body = await _client.get('/seller/rfqs', query: {'limit': '$limit', 'offset': '$offset'});
    return RfqPage.fromJson(Map<String, dynamic>.from(body as Map));
  }

  /// RFQs posted since the seller last opened the RFQ screen.
  Future<int> newCount() async {
    final body = await _client.get('/seller/rfqs/new-count');
    return ((body as Map)['count'] as num?)?.toInt() ?? 0;
  }

  /// The seller opened the RFQ screen: clears the new count.
  Future<void> markSeen() => _client.post('/seller/rfqs/seen', const {});
}
