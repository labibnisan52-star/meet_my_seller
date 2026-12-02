import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/providers/notification_provider.dart';
import 'package:meet_my_app_seller/screens/seller/seller_notifications_screen.dart';
import 'package:provider/provider.dart';
import 'package:meet_my_app_seller/providers/post_feed_controller.dart';
import 'package:meet_my_app_seller/widgets/post/create_post.dart';
import 'package:meet_my_app_seller/widgets/post/post_card.dart';
import 'package:meet_my_app_seller/widgets/market/market_products_view.dart';

/// Discover tab: posts from all stores, newest first.
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final PostFeedController _feed = PostFeedController();
  final ScrollController _scroll = ScrollController();

  /// Discover shows Posts or Products (other sellers' products).
  bool _showProducts = false;

  /// Products are only loaded once the tab is first opened.
  bool _productsOpened = false;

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
      appBar: AppBar(
        backgroundColor: const Color(0xFFFADB2A),
        surfaceTintColor: Colors.transparent,
        foregroundColor: const Color(0xFF0F172A),
        title: const Text(
          'Discover',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22),
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const SellerNotificationsScreen(),
              ),
            ),
            icon: Badge(
              isLabelVisible:
                  context.watch<NotificationProvider>().unreadCount > 0,
              label: Text(
                '${context.watch<NotificationProvider>().unreadCount}',
              ),
              child: const Icon(Icons.notifications_none_rounded),
            ),
          ),
          const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(46),
          child: Row(
            children: [
              _SegmentTab(
                label: 'Posts',
                selected: !_showProducts,
                onTap: () => setState(() => _showProducts = false),
              ),
              _SegmentTab(
                label: 'Products',
                selected: _showProducts,
                onTap: () => setState(() {
                  _showProducts = true;
                  _productsOpened = true;
                }),
              ),
            ],
          ),
        ),
      ),
      body: IndexedStack(
        index: _showProducts ? 1 : 0,
        children: [
          _buildPosts(),
          if (_productsOpened)
            const MarketProductsView()
          else
            const SizedBox.shrink(),
        ],
      ),
    );
  }

  Widget _buildPosts() {
    return ListenableBuilder(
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
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CreatePostCard(onPosted: _feed.prepend),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _FeedChip(
                            label: 'All',
                            selected: _feed.feed == null,
                            onTap: () => _feed.setFeed(null),
                          ),
                          const SizedBox(width: 8),
                          _FeedChip(
                            label: 'Following',
                            selected: _feed.feed == 'following',
                            onTap: () => _feed.setFeed('following'),
                          ),
                        ],
                      ),
                    ],
                  ),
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
    );
  }

  Widget _buildStatus() {
    if (_feed.isLoading) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(
          child: CircularProgressIndicator(color: Color(0xFFFADB2A)),
        ),
      );
    }
    final error = _feed.error;
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: [
          Icon(
            error == null
                ? Icons.dynamic_feed_outlined
                : Icons.cloud_off_rounded,
            size: 44,
            color: const Color(0xFF94A3B8),
          ),
          const SizedBox(height: 12),
          Text(
            error == null ? 'No posts yet' : "Couldn't load posts",
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15.5,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            error ??
                (_feed.feed == 'following'
                    ? 'Follow stores to see their posts here. Open a store and tap Follow.'
                    : 'Be the first to share an update with buyers.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
          ),
          if (error != null)
            TextButton(
              onPressed: _feed.refresh,
              child: const Text('Try again'),
            ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    if (_feed.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_feed.posts.isNotEmpty && !_feed.hasMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            "You're all caught up",
            style: TextStyle(color: Color(0xFF94A3B8)),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class _FeedChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FeedChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      selectedColor: const Color(0xFFFADB2A),
      backgroundColor: Colors.white,
      side: BorderSide(
        color: selected ? const Color(0xFFFADB2A) : const Color(0xFFE5E7EB),
      ),
      labelStyle: TextStyle(
        color: const Color(0xFF0F172A),
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
  }
}

class _SegmentTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _SegmentTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? const Color(0xFF0F172A) : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              color: selected
                  ? const Color(0xFF0F172A)
                  : const Color(0xFF57534E),
            ),
          ),
        ),
      ),
    );
  }
}
