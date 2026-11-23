import 'package:meet_my_app_seller/core/api/api_client.dart';
import 'package:meet_my_app_seller/models/post.dart';

class PostService {
  PostService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  /// Discover feed (newest first), or one store's posts with [sellerId].
  Future<List<Post>> fetchPosts({int limit = 20, int offset = 0, String? sellerId}) async {
    final body = await _client.get('/posts', query: {
      'limit': '$limit',
      'offset': '$offset',
      'seller_id': ?sellerId,
    });
    return (body as List).map((e) => Post.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Post> createPost({
    required String body,
    required List<String> imageUrls,
    required List<String> productIds,
  }) async {
    final res = await _client.post('/posts', {
      'body': body,
      'image_urls': imageUrls,
      'product_ids': productIds,
    });
    return Post.fromJson(res as Map<String, dynamic>);
  }

  Future<Post> updatePost(
    String id, {
    required String body,
    required List<String> imageUrls,
    required List<String> productIds,
  }) async {
    final res = await _client.put('/posts/$id', {
      'body': body,
      'image_urls': imageUrls,
      'product_ids': productIds,
    });
    return Post.fromJson(res as Map<String, dynamic>);
  }

  Future<void> deletePost(String id) => _client.delete('/posts/$id');

  /// Returns the post's new interested count and whether the user is interested.
  Future<({int count, bool interested})> setInterested(String postId, bool interested) async {
    final res = interested
        ? await _client.put('/posts/$postId/interest', null)
        : await _client.delete('/posts/$postId/interest');
    final map = res as Map<String, dynamic>;
    return (
      count: (map['interested_count'] as num?)?.toInt() ?? 0,
      interested: map['is_interested'] as bool? ?? interested,
    );
  }

  Future<List<PostComment>> fetchComments(String postId, {int limit = 100, int offset = 0}) async {
    final body = await _client.get('/posts/$postId/comments', query: {
      'limit': '$limit',
      'offset': '$offset',
    });
    return (body as List).map((e) => PostComment.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<PostComment> addComment(String postId, String body) async {
    final res = await _client.post('/posts/$postId/comments', {'body': body});
    return PostComment.fromJson(res as Map<String, dynamic>);
  }

  Future<void> deleteComment(String postId, String commentId) =>
      _client.delete('/posts/$postId/comments/$commentId');
}
