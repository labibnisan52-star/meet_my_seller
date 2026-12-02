import 'package:flutter/foundation.dart';
import 'package:meet_my_app_seller/models/post.dart';
import 'package:meet_my_app_seller/services/post_service.dart';

/// A paged list of posts: the Discover feed, or one store's posts.
/// Each screen owns its own instance.
class PostFeedController extends ChangeNotifier {
  PostFeedController({this.sellerId, PostService? service}) : _service = service ?? PostService();

  /// Only this store's posts; null for the whole feed.
  final String? sellerId;
  final PostService _service;

  /// 'following' to show only stores I follow; null for all posts.
  String? _feed;
  String? get feed => _feed;

  /// Switches between all posts and Following, and reloads.
  Future<void> setFeed(String? feed) {
    if (feed == _feed) return Future.value();
    _feed = feed;
    _posts = [];
    _hasMore = true;
    return refresh();
  }

  static const int _pageSize = 20;

  List<Post> _posts = [];
  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  String? _error;
  final Set<String> _busy = {};

  List<Post> get posts => _posts;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get hasMore => _hasMore;
  String? get error => _error;
  bool isBusy(String postId) => _busy.contains(postId);

  /// Loads the first page again (pull to refresh / retry).
  Future<void> refresh() async {
    _isLoading = _posts.isEmpty;
    _error = null;
    notifyListeners();
    try {
      final page = await _service.fetchPosts(limit: _pageSize, sellerId: sellerId, feed: _feed);
      _posts = page;
      _hasMore = page.length == _pageSize;
    } catch (e) {
      _error = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadMore() async {
    if (_isLoading || _isLoadingMore || !_hasMore) return;
    _isLoadingMore = true;
    notifyListeners();
    try {
      final page = await _service.fetchPosts(
        limit: _pageSize,
        offset: _posts.length,
        sellerId: sellerId, feed: _feed,
      );
      final known = _posts.map((p) => p.id).toSet();
      _posts = [..._posts, ...page.where((p) => !known.contains(p.id))];
      _hasMore = page.length == _pageSize;
    } catch (_) {
      // Keep what we have; the next scroll retries.
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  void prepend(Post post) {
    _posts = [post, ..._posts.where((p) => p.id != post.id)];
    notifyListeners();
  }

  void replace(Post post) {
    _posts = [for (final p in _posts) p.id == post.id ? post : p];
    notifyListeners();
  }

  void remove(String postId) {
    _posts = _posts.where((p) => p.id != postId).toList();
    notifyListeners();
  }

  /// Optimistic toggle; reverts and rethrows if the server refuses.
  Future<void> toggleInterested(Post post) async {
    if (post.isMine || _busy.contains(post.id)) return;
    final want = !post.isInterested;
    _busy.add(post.id);
    replace(post.copyWith(
      isInterested: want,
      interestedCount: post.interestedCount + (want ? 1 : -1),
    ));
    try {
      final r = await _service.setInterested(post.id, want);
      replace(post.copyWith(isInterested: r.interested, interestedCount: r.count));
    } catch (_) {
      replace(post);
      rethrow;
    } finally {
      _busy.remove(post.id);
      notifyListeners();
    }
  }

  Future<void> delete(Post post) async {
    _busy.add(post.id);
    notifyListeners();
    try {
      await _service.deletePost(post.id);
      remove(post.id);
    } finally {
      _busy.remove(post.id);
      notifyListeners();
    }
  }
}
