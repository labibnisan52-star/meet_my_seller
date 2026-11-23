import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:meet_my_app_seller/core/api/api_client.dart';

class UploadService {
  UploadService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  /// Uploads an image and returns its public URL.
  Future<String> uploadImage(XFile image) async {
    final file = http.MultipartFile.fromBytes(
      'file', // must match the FastAPI parameter name
      await image.readAsBytes(),
      filename: image.name,
    );
    final body = await _client.postMultipart('/uploads/image', file);
    return (body as Map<String, dynamic>)['url'] as String;
  }
}
