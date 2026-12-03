import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:meet_my_app_seller/core/api/api_client.dart';
import 'package:meet_my_app_seller/models/chat.dart';

/// Seller side of chat (/seller/chats/...). New messages also arrive live
/// through Supabase Realtime (see SellerChatProvider and SellerChatScreen).
class ChatService {
  ChatService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  /// Opens (or creates) the conversation with an order's buyer.
  Future<Conversation> startFromOrder(String orderId) async => Conversation.fromJson(
      Map<String, dynamic>.from(await _client.post('/seller/chats/from-order/$orderId', const {}) as Map));

  /// Opens (or creates) the conversation with the buyer of an RFQ.
  Future<Conversation> startFromRfq(String rfqId) async => Conversation.fromJson(
      Map<String, dynamic>.from(await _client.post('/seller/rfqs/$rfqId/chat', const {}) as Map));

  /// Opens (or creates) a conversation with another store.
  Future<Conversation> startWithSeller(String sellerId) async => Conversation.fromJson(Map<String, dynamic>.from(
      await _client.post('/seller/chats/with-seller', {'seller_id': sellerId}) as Map));

  Future<Conversation> get(String conversationId) async =>
      Conversation.fromJson(Map<String, dynamic>.from(await _client.get('/seller/chats/$conversationId') as Map));

  Future<List<Conversation>> list({int limit = 30, int offset = 0}) async {
    final body = await _client.get('/seller/chats', query: {'limit': '$limit', 'offset': '$offset'});
    return (body as List).whereType<Map>().map((m) => Conversation.fromJson(Map<String, dynamic>.from(m))).toList();
  }

  Future<List<ChatMessage>> messages(String conversationId, {int limit = 50, DateTime? before}) async {
    final body = await _client.get('/seller/chats/$conversationId/messages', query: {
      'limit': '$limit',
      if (before != null) 'before': before.toUtc().toIso8601String(),
    });
    return (body as List).whereType<Map>().map((m) => ChatMessage.fromJson(Map<String, dynamic>.from(m))).toList();
  }

  Future<ChatMessage> send(String conversationId, {String? body, String? imageUrl, String? orderId}) async {
    final res = await _client.post('/seller/chats/$conversationId/messages', {
      'body': ?body,
      'image_url': ?imageUrl,
      'order_id': ?orderId,
    });
    return ChatMessage.fromJson(Map<String, dynamic>.from(res as Map));
  }

  Future<void> markRead(String conversationId) => _client.post('/seller/chats/$conversationId/read', const {});

  Future<String> uploadPhoto(XFile photo) async {
    final bytes = await photo.readAsBytes();
    final res = await _client.postMultipart(
      '/uploads/chat-image',
      http.MultipartFile.fromBytes('file', bytes, filename: photo.name.isNotEmpty ? photo.name : 'photo.jpg'),
    );
    return (res as Map)['url'] as String;
  }
}
