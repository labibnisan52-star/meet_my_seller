import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/common/appBar/primary_appBar.dart';
import 'package:meet_my_app_seller/providers/post_feed_controller.dart';
import 'package:meet_my_app_seller/widgets/post/create_post.dart';
import 'package:meet_my_app_seller/widgets/post/post_card.dart';

/// Discover tab: posts from all stores, newest first.
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final PostFeedController _feed = PostFeedController();
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _feed.refresh();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 600) _feed.loadMore();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FA),
      appBar: Primary_AppBar(textColor: Colors.black),
      body: ListenableBuilder(
        listenable: _feed,
        builder: (context, _) {
          final posts = _feed.posts;
          return RefreshIndicator(
            color: const Color(0xFFFADB2A),
            onRefresh: _feed.refresh,
            child: ListView.builder(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              // header + posts (or one status row) + footer
              itemCount: 2 + (posts.isEmpty ? 1 : posts.length),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: CreatePostCard(onPosted: _feed.prepend),
                  );
                }
                if (posts.isEmpty && i == 1) return _buildStatus();
                if (i <= posts.length) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: PostCard(post: posts[i - 1], controller: _feed),
                  );
                }
                return _buildFooter();
              },
            ),
          );
        },
      ),
    );
  }

  Widget _buildStatus() {
    if (_feed.isLoading) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(child: CircularProgressIndicator(color: Color(0xFFFADB2A))),
      );
    }
    final error = _feed.error;
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: [
          Icon(
            error == null ? Icons.dynamic_feed_outlined : Icons.cloud_off_rounded,
            size: 44,
            color: const Color(0xFF94A3B8),
          ),
          const SizedBox(height: 12),
          Text(
            error == null ? 'No posts yet' : "Couldn't load posts",
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, color: Color(0xFF0F172A)),
          ),
          const SizedBox(height: 6),
          Text(
            error ?? 'Be the first to share an update with buyers.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
          ),
          if (error != null)
            TextButton(onPressed: _feed.refresh, child: const Text('Try again')),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    if (_feed.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }
    if (_feed.posts.isNotEmpty && !_feed.hasMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(child: Text("You're all caught up", style: TextStyle(color: Color(0xFF94A3B8)))),
      );
    }
    return const SizedBox.shrink();
  }
}
