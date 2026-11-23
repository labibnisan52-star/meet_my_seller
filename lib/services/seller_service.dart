import 'package:meet_my_app_seller/core/api/api_client.dart';
import 'package:meet_my_app_seller/models/seller_model.dart';

class SellerService {
  SellerService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  /// Loads the signed-in seller. The backend creates the profile on first call.
  Future<Seller> fetchMe() async {
    final body = await _client.get('/me');
    return Seller.fromJson(body as Map<String, dynamic>);
  }

  /// Another store's public profile.
  Future<Seller> fetchSeller(String id) async {
    final body = await _client.get('/sellers/$id');
    return Seller.fromJson(body as Map<String, dynamic>);
  }

  Future<Seller> updateMe(Map<String, dynamic> changes) async {
    final body = await _client.patch('/me', changes);
    return Seller.fromJson(body as Map<String, dynamic>);
  }
}
