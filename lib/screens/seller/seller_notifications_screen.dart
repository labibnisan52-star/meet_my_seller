import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/screens/seller/rfq/seller_rfqs_screen.dart';
import 'package:meet_my_app_seller/screens/seller/network_screen.dart';
import 'package:meet_my_app_seller/models/app_notification.dart';
import 'package:meet_my_app_seller/models/post.dart' show timeAgo;
import 'package:meet_my_app_seller/providers/notification_provider.dart';
import 'package:meet_my_app_seller/screens/seller/chat/seller_chat_screen.dart';
import 'package:meet_my_app_seller/screens/seller/incomplete_orders_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_order_details_screen.dart';
import 'package:meet_my_app_seller/services/chat_service.dart';
import 'package:meet_my_app_seller/services/post_service.dart';
import 'package:meet_my_app_seller/widgets/post/comments_sheet.dart';
import 'package:provider/provider.dart';

const Color _ink = Color(0xFF0F172A);
const Color _muted = Color(0xFF64748B);
const Color _unreadBg = Color(0xFFFFF8DC);
const Color _dot = Color(0xFFD97706);

/// The store's notifications: new orders, cancellations, messages, post
/// activity and incomplete checkouts. Tapping one opens what it is about.
class SellerNotificationsScreen extends StatefulWidget {
  const SellerNotificationsScreen({super.key});

  @override
  State<SellerNotificationsScreen> createState() => _SellerNotificationsScreenState();
}

class _SellerNotificationsScreenState extends State<SellerNotificationsScreen> {
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<NotificationProvider>().refresh(quiet: true);
    });
  }

  Future<void> _open(AppNotification n) async {
    if (_opening) return;
    context.read<NotificationProvider>().markRead(n);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _opening = true);
    try {
      if (n.orderId != null) {
        navigator.push(MaterialPageRoute(builder: (_) => SellerOrderDetailsScreen(orderId: n.orderId!)));
      } else if (n.conversationId != null) {
        final conv = await ChatService().get(n.conversationId!);
        navigator.push(MaterialPageRoute(builder: (_) => SellerChatScreen(conversation: conv)));
      } else if (n.postId != null) {
        final post = await PostService().getPost(n.postId!);
        if (mounted) await showCommentsSheet(context, post, onCountChanged: (_) {});
      } else if (n.type == 'incomplete_checkout') {
        navigator.push(MaterialPageRoute(builder: (_) => const IncompleteOrdersScreen()));
      } else if (n.type == 'connection_request') {
        navigator.push(MaterialPageRoute(builder: (_) => const NetworkScreen()));
      } else if (n.type == 'connection_accepted') {
        navigator.push(MaterialPageRoute(builder: (_) => const NetworkScreen(initialTab: NetworkTab.connections)));
      } else if (n.type == 'new_rfq') {
        navigator.push(MaterialPageRoute(builder: (_) => const SellerRfqsScreen()));
      } else if (n.type == 'new_follower') {
        navigator.push(MaterialPageRoute(builder: (_) => const NetworkScreen(initialTab: NetworkTab.followers)));
      }
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  static String _kind(String type) => switch (type) {
        'new_order' => 'New order',
        'order_cancelled' => 'Cancelled',
        'message' => 'Message',
        'new_follower' => 'New follower',
        'connection_request' => 'Connect request',
        'connection_accepted' => 'Connected',
        'post_comment' => 'Comment',
        'comment_reply' => 'Reply',
        'comment_like' => 'Like',
        'post_interest' => 'Interested',
        'incomplete_checkout' => 'Incomplete order',
        'new_rfq' => 'RFQ',
        _ => 'Update',
      };

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<NotificationProvider>();
    final items = provider.items;
    return Scaffold(
      backgroundColor: const Color(0xFFF5F3EF),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFADB2A),
        surfaceTintColor: Colors.transparent,
        title: const Text('Notifications', style: TextStyle(color: _ink, fontSize: 18, fontWeight: FontWeight.w700)),
        actions: [
          if (provider.unreadCount > 0)
            TextButton(
              onPressed: provider.markAllRead,
              child: const Text('Mark all read', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
        ],
        bottom: _opening
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: RefreshIndicator(
        onRefresh: () => context.read<NotificationProvider>().refresh(),
        child: !provider.hasLoaded && provider.isLoading
            ? ListView(children: const [SizedBox(height: 200), Center(child: CircularProgressIndicator())])
            : items.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(32),
                    children: [
                      const SizedBox(height: 80),
                      Text(provider.error ?? 'No notifications yet.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _ink)),
                      const SizedBox(height: 8),
                      const Text(
                        'New orders, messages from buyers and activity on your posts will appear here.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, height: 1.5, color: _muted),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (context, i) {
                      final n = items[i];
                      return Material(
                        color: n.isRead ? Colors.white : _unreadBg,
                        child: InkWell(
                          onTap: () => _open(n),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  margin: const EdgeInsets.only(top: 6, right: 10),
                                  decoration: BoxDecoration(
                                    color: n.isRead ? Colors.transparent : _dot,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(n.title,
                                          style: TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: n.isRead ? FontWeight.w600 : FontWeight.w800,
                                              color: _ink)),
                                      if (n.body != null) ...[
                                        const SizedBox(height: 2),
                                        Text(n.body!,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 13.5, height: 1.4, color: Color(0xFF334155))),
                                      ],
                                      const SizedBox(height: 4),
                                      Text(
                                        '${_kind(n.type)} · ${n.createdAt == null ? '' : timeAgo(n.createdAt!)}',
                                        style: const TextStyle(fontSize: 12, color: _muted),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}
