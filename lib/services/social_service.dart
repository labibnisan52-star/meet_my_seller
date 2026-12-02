import 'package:meet_my_app_seller/core/api/api_client.dart';
import 'package:meet_my_app_seller/models/social.dart';

/// Follow & Connect (/social/...).
class SocialService {
  SocialService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  Future<StoreSocial> store(String sellerId) async =>
      StoreSocial.fromJson(Map<String, dynamic>.from(await _client.get('/social/stores/$sellerId') as Map));

  Future<SocialSummary> summary() async =>
      SocialSummary.fromJson(Map<String, dynamic>.from(await _client.get('/social/summary') as Map));

  Future<void> follow(String sellerId) => _client.post('/social/stores/$sellerId/follow', const {});

  Future<void> unfollow(String sellerId) => _client.delete('/social/stores/$sellerId/follow');

  /// Sends a request (or accepts theirs, if they already asked).
  Future<ConnectStatus> connect(String userId) async {
    final res = Map<String, dynamic>.from(await _client.post('/social/connections', {'user_id': userId}) as Map);
    return ConnectStatus(res['id'] as String, res['status'] as String? ?? 'requested');
  }

  Future<void> accept(String connectionId) => _client.post('/social/connections/$connectionId/accept', const {});

  /// Declines, cancels or removes.
  Future<void> remove(String connectionId) => _client.delete('/social/connections/$connectionId');

  Future<List<ConnectionItem>> connections(String kind) async {
    final body = await _client.get('/social/connections', query: {'kind': kind, 'limit': '100'});
    return (body as List).whereType<Map>().map((m) => ConnectionItem.fromJson(Map<String, dynamic>.from(m))).toList();
  }

  Future<List<SocialPerson>> followers() => _people('/social/followers');

  Future<List<SocialPerson>> following() => _people('/social/following');

  Future<List<SocialPerson>> _people(String path) async {
    final body = await _client.get(path, query: {'limit': '100'});
    return (body as List).whereType<Map>().map((m) => SocialPerson.fromJson(Map<String, dynamic>.from(m))).toList();
  }
}
