import 'package:meet_my_app_seller/core/api/api_client.dart';
import 'package:meet_my_app_seller/models/post.dart';

class PostService {
  PostService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  /// Discover feed (newest first), or one store's posts with [sellerId].
  /// [feed]: 'following' for posts from stores I follow; null for everyone.
  Future<List<Post>> fetchPosts({int limit = 20, int offset = 0, String? sellerId, String? feed}) async {
    final body = await _client.get('/posts', query: {
      'limit': '$limit',
      'offset': '$offset',
      'seller_id': ?sellerId,
      'feed': ?feed,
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

  Future<Post> getPost(String id) async =>
      Post.fromJson(Map<String, dynamic>.from(await _client.get('/posts/$id') as Map));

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

  /// Top-level comments, oldest first; each has its reply count.
  Future<List<PostComment>> fetchComments(String postId, {int limit = 100, int offset = 0}) async {
    final body = await _client.get('/posts/$postId/comments', query: {
      'limit': '$limit',
      'offset': '$offset',
      'threaded': 'true',
    });
    return (body as List).map((e) => PostComment.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<PostComment>> fetchReplies(String postId, String commentId) async {
    final body = await _client.get('/posts/$postId/comments/$commentId/replies');
    return (body as List).map((e) => PostComment.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// [parentId]: reply to that comment (replies to replies join its thread).
  Future<PostComment> addComment(String postId, String body, {String? parentId}) async {
    final res = await _client.post('/posts/$postId/comments', {'body': body, 'parent_id': ?parentId});
    return PostComment.fromJson(res as Map<String, dynamic>);
  }

  /// Returns (likeCount, isLiked).
  Future<(int, bool)> setCommentLiked(String postId, String commentId, bool liked) async {
    final path = '/posts/$postId/comments/$commentId/like';
    final res = Map<String, dynamic>.from((liked ? await _client.put(path, const {}) : await _client.delete(path)) as Map);
    return ((res['like_count'] as num?)?.toInt() ?? 0, res['is_liked'] == true);
  }

  Future<void> deleteComment(String postId, String commentId) =>
      _client.delete('/posts/$postId/comments/$commentId');
}
