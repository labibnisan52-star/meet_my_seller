import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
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

  /// Latest "Get verified" request: status is none | pending | approved | rejected.
  Future<({String status, String? adminNote})> verification() async {
    final body = Map<String, dynamic>.from(await _client.get('/me/verification') as Map);
    return (status: body['status'] as String? ?? 'none', adminNote: body['admin_note'] as String?);
  }

  /// Sends 1–3 documents (trade licence, NID…) for verification.
  Future<void> requestVerification(List<XFile> files, {String? note}) async {
    final parts = <http.MultipartFile>[];
    for (final f in files) {
      parts.add(http.MultipartFile.fromBytes('files', await f.readAsBytes(),
          filename: f.name.isNotEmpty ? f.name : 'document.jpg'));
    }
    await _client.postMultipartFiles('/me/verification', parts, fields: {
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
  }

  /// Permanently deletes the account. [confirm] must be "DELETE".
  Future<void> deleteAccount(String confirm) => _client.post('/me/delete', {'confirm': confirm});

  Future<Seller> updateMe(Map<String, dynamic> changes) async {
    final body = await _client.patch('/me', changes);
    return Seller.fromJson(body as Map<String, dynamic>);
  }
}
