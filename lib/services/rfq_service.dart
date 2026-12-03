import 'package:meet_my_app_seller/core/api/api_client.dart';
import 'package:meet_my_app_seller/models/rfq.dart';

/// Buyers' RFQs in the categories this seller sells (/seller/rfqs).
class RfqService {
  RfqService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  Future<RfqPage> list({int limit = 30, int offset = 0}) async {
    final body = await _client.get('/seller/rfqs', query: {'limit': '$limit', 'offset': '$offset'});
    return RfqPage.fromJson(Map<String, dynamic>.from(body as Map));
  }
}
