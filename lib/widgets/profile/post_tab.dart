import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/providers/post_feed_controller.dart';
import 'package:meet_my_app_seller/widgets/post/create_post.dart';
import 'package:meet_my_app_seller/widgets/post/post_card.dart';
import 'package:provider/provider.dart';

/// The signed-in seller's own posts, with a "share an update" prompt.
class PostTab extends StatefulWidget {
  const PostTab({super.key});

  @override
  State<PostTab> createState() => _PostTabState();
}

class _PostTabState extends State<PostTab> {
  late final PostFeedController _posts;

  @override
  void initState() {
    super.initState();
    _posts = PostFeedController(sellerId: context.read<AuthProvider>().seller?.id)..refresh();
  }

  @override
  void dispose() {
    _posts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _posts,
      builder: (context, _) => Column(
        children: [
          CreatePostCard(onPosted: _posts.prepend),
          const SizedBox(height: 12),
          if (_posts.isLoading)
            const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())
          else
            for (final post in _posts.posts)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PostCard(post: post, controller: _posts, linkToStore: false),
              ),
        ],
      ),
    );
  }
}
