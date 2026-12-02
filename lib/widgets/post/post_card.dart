import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/models/post.dart';
import 'package:meet_my_app_seller/models/product_summary.dart';
import 'package:meet_my_app_seller/providers/post_feed_controller.dart';
import 'package:meet_my_app_seller/screens/create_post_screen.dart';
import 'package:meet_my_app_seller/screens/seller/chat/seller_chat_screen.dart';
import 'package:meet_my_app_seller/screens/seller/profile/seller_store_page.dart';
import 'package:meet_my_app_seller/screens/seller/seller_product_details_screen.dart';
import 'package:meet_my_app_seller/widgets/post/comments_sheet.dart';

const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kMuted = Color(0xFF94A3B8);
const _kBorder = Color(0xFFE5E7EB);
const _kYellow = Color(0xFFFADB2A);
const _kDanger = Color(0xFFDC2626);

enum _PostAction { edit, delete, message }

class PostCard extends StatelessWidget {
  final Post post;
  final PostFeedController controller;

  /// False on a store page, where tapping the author would reopen the same store.
  final bool linkToStore;

  const PostCard({
    super.key,
    required this.post,
    required this.controller,
    this.linkToStore = true,
  });

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  void _openStore(BuildContext context) {
    if (!linkToStore) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => post.isMine
            ? const SellerStorePage(isPreview: true)
            : SellerStorePage(isPreview: true, sellerId: post.author.id),
      ),
    );
  }

  Future<void> _onAction(BuildContext context, _PostAction action) async {
    switch (action) {
      case _PostAction.message:
        await openChatWithSeller(context, sellerId: post.author.id);
      case _PostAction.edit:
        final updated = await Navigator.push<Post>(
          context,
          MaterialPageRoute(builder: (_) => CreatePostScreen(post: post)),
        );
        if (updated != null) controller.replace(updated);
      case _PostAction.delete:
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Delete post?'),
            content: const Text('The post, its photos and all comments will be removed. This cannot be undone.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Delete', style: TextStyle(color: _kDanger, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );
        if (ok != true || !context.mounted) return;
        try {
          await controller.delete(post);
          if (context.mounted) _snack(context, 'Post deleted');
        } catch (e) {
          if (context.mounted) _snack(context, 'Could not delete: $e');
        }
    }
  }

  Future<void> _toggleInterested(BuildContext context) async {
    try {
      await controller.toggleInterested(post);
    } catch (e) {
      if (context.mounted) _snack(context, 'Could not update: $e');
    }
  }

  Future<void> _openComments(BuildContext context) {
    return showCommentsSheet(
      context,
      post,
      onCountChanged: (count) {
        // Read the latest copy: Interested may have changed meanwhile.
        final current = controller.posts.where((p) => p.id == post.id).firstOrNull ?? post;
        if (count != current.commentCount) controller.replace(current.copyWith(commentCount: count));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = controller.isBusy(post.id);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _kBorder),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: linkToStore ? () => _openStore(context) : null,
                    borderRadius: BorderRadius.circular(8),
                    child: Row(
                      children: [
                        _AuthorLogo(author: post.author),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      post.author.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: _kNavy),
                                    ),
                                  ),
                                  if (post.author.isVerified) ...[
                                    const SizedBox(width: 4),
                                    const Icon(Icons.verified, color: Colors.blue, size: 15),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 1),
                              Text(
                                [
                                  post.author.businessType,
                                  timeAgo(post.createdAt),
                                ].whereType<String>().join(' · '),
                                style: const TextStyle(color: _kMuted, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (!post.isMine)
                  PopupMenuButton<_PostAction>(
                    tooltip: 'Post actions',
                    icon: const Icon(Icons.more_horiz, color: _kSlate),
                    color: Colors.white,
                    onSelected: (a) => _onAction(context, a),
                    itemBuilder: (_) => [
                      PopupMenuItem(value: _PostAction.message, child: Text('Message ${post.author.name}')),
                    ],
                  ),
                if (post.isMine)
                  busy
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: _kNavy),
                          ),
                        )
                      : PopupMenuButton<_PostAction>(
                          tooltip: 'Post actions',
                          icon: const Icon(Icons.more_horiz, color: _kSlate),
                          color: Colors.white,
                          onSelected: (a) => _onAction(context, a),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: _PostAction.edit, child: Text('Edit post')),
                            PopupMenuItem(
                              value: _PostAction.delete,
                              child: Text('Delete post', style: TextStyle(color: _kDanger)),
                            ),
                          ],
                        ),
              ],
            ),
          ),
          if (post.body.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: _ExpandableText(post.body),
            ),
          if (post.imageUrls.isNotEmpty) _PostImages(urls: post.imageUrls),
          if (post.products.isNotEmpty)
            _TaggedProducts(products: post.products, openable: post.isMine),
          const Divider(height: 1, color: _kBorder),
          Row(
            children: [
              Expanded(
                // Everyone, including the post's author, can mark Interested.
                child: _FooterButton(
                  icon: post.isInterested ? Icons.thumb_up_alt : Icons.thumb_up_alt_outlined,
                  label: post.interestedCount > 0 ? 'Interested · ${post.interestedCount}' : 'Interested',
                  active: post.isInterested,
                  onTap: busy ? null : () => _toggleInterested(context),
                ),
              ),
              Container(width: 1, height: 24, color: _kBorder),
              Expanded(
                child: _FooterButton(
                  icon: Icons.chat_bubble_outline_rounded,
                  label: post.commentCount > 0 ? 'Comments · ${post.commentCount}' : 'Comment',
                  onTap: () => _openComments(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AuthorLogo extends StatelessWidget {
  final PostAuthor author;

  const _AuthorLogo({required this.author});

  @override
  Widget build(BuildContext context) {
    final initials = Center(
      child: Text(author.initials, style: const TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 14)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 40,
        height: 40,
        color: _kYellow,
        child: author.logoUrl == null
            ? initials
            : Image.network(author.logoUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => initials),
      ),
    );
  }
}

class _ExpandableText extends StatefulWidget {
  final String text;

  const _ExpandableText(this.text);

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  static const int _collapsedLines = 5;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 14, color: Color(0xFF1F2937), height: 1.45);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: _collapsedLines,
          textDirection: Directionality.of(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              style: style,
              maxLines: _expanded ? null : _collapsedLines,
              overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
            ),
            if (overflows)
              GestureDetector(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _expanded ? 'See less' : 'See more',
                    style: const TextStyle(color: _kSlate, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PostImages extends StatefulWidget {
  final List<String> urls;

  const _PostImages({required this.urls});

  @override
  State<_PostImages> createState() => _PostImagesState();
}

class _PostImagesState extends State<_PostImages> {
  int _index = 0;

  void _openViewer(int initial) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            PageView.builder(
              controller: PageController(initialPage: initial),
              itemCount: widget.urls.length,
              itemBuilder: (_, i) => InteractiveViewer(
                child: Center(child: Image.network(widget.urls[i], fit: BoxFit.contain)),
              ),
            ),
            SafeArea(
              child: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final urls = widget.urls;
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: Stack(
        children: [
          PageView.builder(
            itemCount: urls.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => _openViewer(i),
              child: Image.network(
                urls[i],
                fit: BoxFit.cover,
                width: double.infinity,
                errorBuilder: (_, _, _) => const ColoredBox(
                  color: Color(0xFFF1F5F9),
                  child: Center(child: Icon(Icons.broken_image_outlined, color: _kMuted)),
                ),
              ),
            ),
          ),
          if (urls.length > 1)
            Positioned(
              top: 10,
              right: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  '${_index + 1}/${urls.length}',
                  style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TaggedProducts extends StatelessWidget {
  final List<ProductSummary> products;

  /// The author can jump to their own product's details.
  final bool openable;

  const _TaggedProducts({required this.products, required this.openable});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 76,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        itemCount: products.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final p = products[i];
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: openable
                ? () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => SellerProductDetailsScreen(productId: p.id)),
                    )
                : null,
            child: Container(
              width: 210,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _kBorder),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: p.coverUrl == null
                          ? const ColoredBox(color: Color(0xFFF1F5F9))
                          : Image.network(p.coverUrl!, fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFF1F5F9))),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: _kNavy)),
                        const SizedBox(height: 2),
                        Text(
                          '${p.priceRangeText} · MOQ ${p.moq}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _kSlate, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FooterButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const _FooterButton({required this.icon, required this.label, this.active = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = active ? const Color(0xFFB8860B) : _kSlate;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 13, fontWeight: active ? FontWeight.w700 : FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
