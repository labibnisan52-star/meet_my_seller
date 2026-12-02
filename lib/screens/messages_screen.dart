import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:meet_my_app_seller/models/chat.dart';
import 'package:meet_my_app_seller/providers/seller_chat_provider.dart';
import 'package:meet_my_app_seller/screens/seller/chat/seller_chat_screen.dart';
import 'package:provider/provider.dart';

const Color _ink = Color(0xFF0F172A);
const Color _muted = Color(0xFF6B665E);
const Color _yellow = Color(0xFFFADB2A);

/// The store's chats with buyers, most recent first. Updates live.
class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<SellerChatProvider>().refresh(quiet: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final chats = context.watch<SellerChatProvider>();
    final list = chats.conversations;
    return Scaffold(
      backgroundColor: const Color(0xFFF5F3EF),
      appBar: AppBar(
        backgroundColor: _yellow,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        title: const Text('Messages', style: TextStyle(color: _ink, fontSize: 20, fontWeight: FontWeight.w700)),
      ),
      body: RefreshIndicator(
        onRefresh: () => context.read<SellerChatProvider>().refresh(),
        child: !chats.hasLoaded && chats.isLoading
            ? ListView(children: const [SizedBox(height: 200), Center(child: CircularProgressIndicator())])
            : list.isEmpty
                ? ListView(
                    padding: const EdgeInsets.all(32),
                    children: [
                      const SizedBox(height: 80),
                      Text(
                        chats.error ?? 'No messages yet.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _ink),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Buyers and other sellers can message you from your products and store page. '
                        'You can message a buyer from any of their orders.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, height: 1.5, color: _muted),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (context, i) => _Tile(conversation: list[i]),
                  ),
      ),
    );
  }
}

String _when(DateTime? t) {
  if (t == null) return '';
  final now = DateTime.now();
  if (DateUtils.isSameDay(t, now)) return DateFormat('h:mm a').format(t);
  if (DateUtils.isSameDay(t, now.subtract(const Duration(days: 1)))) return 'Yesterday';
  return DateFormat(t.year == now.year ? 'd MMM' : 'd MMM yyyy').format(t);
}

class _Tile extends StatelessWidget {
  final Conversation conversation;
  const _Tile({required this.conversation});

  @override
  Widget build(BuildContext context) {
    final c = conversation;
    final unread = c.unread > 0;
    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SellerChatScreen(conversation: c))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              ChatInitials(name: c.other.name, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(c.other.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 15.5, fontWeight: unread ? FontWeight.w800 : FontWeight.w700, color: _ink)),
                        ),
                        Text(_when(c.lastMessageAt), style: const TextStyle(fontSize: 12, color: _muted)),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.lastMessagePreview ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: unread ? FontWeight.w700 : FontWeight.normal,
                              color: unread ? _ink : _muted,
                            ),
                          ),
                        ),
                        if (unread)
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(color: _yellow, borderRadius: BorderRadius.circular(10)),
                            child: Text('${c.unread}',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _ink)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
