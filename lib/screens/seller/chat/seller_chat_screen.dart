import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:meet_my_app_seller/models/chat.dart';
import 'package:meet_my_app_seller/providers/seller_chat_provider.dart';
import 'package:meet_my_app_seller/screens/seller/seller_order_details_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_product_details_screen.dart';
import 'package:meet_my_app_seller/services/chat_service.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const Color _ink = Color(0xFF0F172A);
const Color _surface = Color(0xFFF5F3EF);
const Color _hairline = Color(0xFFE6E2DA);
const Color _yellow = Color(0xFFFADB2A);
const Color _gold = Color(0xFF6D5100);
const Color _muted = Color(0xFF6B665E);

/// An order card sent with the next message.
class ChatAttachment {
  final ChatOrderCard order;
  const ChatAttachment.order(this.order);
}

/// Opens (or starts) a chat with another store.
Future<void> openChatWithSeller(BuildContext context, {required String sellerId}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  try {
    final conv = await ChatService().startWithSeller(sellerId);
    navigator.push(MaterialPageRoute(builder: (_) => SellerChatScreen(conversation: conv)));
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.toString())));
  }
}

/// Opens the chat with the buyer who posted an RFQ, with a reply started.
Future<void> openChatFromRfq(BuildContext context, {required String rfqId, String? draft}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  try {
    final conv = await ChatService().startFromRfq(rfqId);
    navigator.push(MaterialPageRoute(builder: (_) => SellerChatScreen(conversation: conv, draft: draft)));
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.toString())));
  }
}

/// Opens the chat with an order's buyer, with the order attached.
Future<void> openChatFromOrder(BuildContext context, {required String orderId, ChatOrderCard? order}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  try {
    final conv = await ChatService().startFromOrder(orderId);
    navigator.push(MaterialPageRoute(
      builder: (_) => SellerChatScreen(conversation: conv, about: order == null ? null : ChatAttachment.order(order)),
    ));
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.toString())));
  }
}

class SellerChatScreen extends StatefulWidget {
  final Conversation conversation;
  final ChatAttachment? about;

  /// Text put in the message box to start with (the seller can edit it).
  final String? draft;

  const SellerChatScreen({super.key, required this.conversation, this.about, this.draft});

  @override
  State<SellerChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<SellerChatScreen> {
  final _service = ChatService();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<ChatMessage> _messages = [];
  late final SellerChatProvider _chats;
  RealtimeChannel? _channel;
  Timer? _fallback;

  ChatAttachment? _about;
  bool _loading = true;
  bool _loadingOlder = false;
  bool _hasOlder = true;
  bool _sending = false;
  String? _error;

  String get _id => widget.conversation.id;

  @override
  void initState() {
    super.initState();
    _about = widget.about;
    if (widget.draft != null) _input.text = widget.draft!;
    _chats = context.read<SellerChatProvider>();
    _chats.openConversationId = _id;
    _load();
    _listen();
    _scroll.addListener(() {
      if (_scroll.position.pixels <= 80) _loadOlder();
    });
  }

  @override
  void dispose() {
    if (_chats.openConversationId == _id) _chats.openConversationId = null;
    _fallback?.cancel();
    final channel = _channel;
    if (channel != null) Supabase.instance.client.removeChannel(channel);
    _input.dispose();
    _scroll.dispose();
    _chats.refresh(quiet: true);
    super.dispose();
  }

  void _listen() {
    _channel = Supabase.instance.client
        .channel('chat-$_id')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'conversation_id', value: _id),
          callback: (payload) {
            final msg = ChatMessage.fromJson(Map<String, dynamic>.from(payload.newRecord));
            // Cards need the backend's details; plain messages can be shown as is.
            msg.missingCard ? _pollNew() : _addMessages([msg]);
          },
        )
        .subscribe();
    // Fallback in case the live connection drops.
    _fallback = Timer.periodic(const Duration(seconds: 20), (_) => _pollNew());
  }

  Future<void> _load() async {
    try {
      final list = await _service.messages(_id);
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll(list);
        _hasOlder = list.length == 50;
        _loading = false;
      });
      _scrollToEnd(jump: true);
      _markRead();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _pollNew() async {
    try {
      final latest = await _service.messages(_id, limit: 20);
      if (mounted) _addMessages(latest);
    } catch (_) {}
  }

  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasOlder || _messages.isEmpty) return;
    setState(() => _loadingOlder = true);
    try {
      final older = await _service.messages(_id, before: _messages.first.createdAt);
      if (!mounted) return;
      setState(() {
        _messages.insertAll(0, older.where((m) => !_messages.any((e) => e.id == m.id)));
        _hasOlder = older.length == 50;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  void _addMessages(List<ChatMessage> incoming) {
    var addedFromOther = false;
    final me = Supabase.instance.client.auth.currentUser?.id;
    setState(() {
      for (final m in incoming) {
        final i = _messages.indexWhere((e) => e.id == m.id);
        if (i >= 0) {
          // Replace a card-less live copy with the full one.
          if (_messages[i].missingCard && !m.missingCard) _messages[i] = m;
          continue;
        }
        _messages.add(m);
        if (m.senderId != me) addedFromOther = true;
      }
      _messages.sort((a, b) => (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)));
    });
    _scrollToEnd();
    if (addedFromOther) _markRead();
  }

  void _markRead() => _service.markRead(_id).catchError((_) {});

  void _scrollToEnd({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      jump ? _scroll.jumpTo(end) : _scroll.animateTo(end, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    });
  }

  Future<void> _send({String? imageUrl}) async {
    final text = _input.text.trim();
    final about = _about;
    if (_sending || (text.isEmpty && imageUrl == null && about == null)) return;
    setState(() => _sending = true);
    try {
      final msg = await _service.send(
        _id,
        body: text.isEmpty ? null : text,
        imageUrl: imageUrl,
        orderId: about?.order.id,
      );
      if (!mounted) return;
      _input.clear();
      setState(() => _about = null);
      _addMessages([msg]);
    } catch (e) {
      if (mounted) _snack(e.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendPhoto() async {
    final photo = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
    if (photo == null || !mounted) return;
    setState(() => _sending = true);
    try {
      final url = await _service.uploadPhoto(photo);
      if (!mounted) return;
      setState(() => _sending = false);
      await _send(imageUrl: url);
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        _snack(e.toString());
      }
    }
  }

  void _snack(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final other = widget.conversation.other;
    return Scaffold(
      backgroundColor: _surface,
      appBar: AppBar(
        backgroundColor: _yellow,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 0,
        title: Row(
          children: [
            _Initials(name: other.name, size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(other.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _ink)),
                  Text(other.isSeller ? 'Seller' : 'Buyer', style: const TextStyle(fontSize: 12, color: _muted)),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(child: _buildMessages()),
          if (_about != null) _AboutBar(about: _about!, onRemove: () => setState(() => _about = null)),
          _Composer(
            controller: _input,
            sending: _sending,
            onSend: () => _send(),
            onPhoto: _sendPhoto,
          ),
        ],
      ),
    );
  }

  Widget _buildMessages() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && _messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: _muted)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });
                  _load();
                },
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    if (_messages.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Messages with this buyer appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.5, color: _muted),
          ),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      itemCount: _messages.length + (_loadingOlder ? 1 : 0),
      itemBuilder: (context, i) {
        if (_loadingOlder && i == 0) {
          return const Padding(
            padding: EdgeInsets.all(8),
            child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          );
        }
        final index = _loadingOlder ? i - 1 : i;
        final m = _messages[index];
        final prev = index > 0 ? _messages[index - 1] : null;
        final newDay = prev?.createdAt == null ||
            m.createdAt == null ||
            !DateUtils.isSameDay(prev!.createdAt, m.createdAt);
        return Column(
          children: [
            if (newDay && m.createdAt != null) _DayLabel(m.createdAt!),
            _Bubble(message: m),
          ],
        );
      },
    );
  }
}

class _DayLabel extends StatelessWidget {
  final DateTime day;
  const _DayLabel(this.day);

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final label = DateUtils.isSameDay(day, now)
        ? 'Today'
        : DateUtils.isSameDay(day, now.subtract(const Duration(days: 1)))
            ? 'Yesterday'
            : DateFormat(day.year == now.year ? 'd MMM' : 'd MMM yyyy').format(day);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _muted)),
    );
  }
}

class _Bubble extends StatelessWidget {
  final ChatMessage message;
  const _Bubble({required this.message});

  @override
  Widget build(BuildContext context) {
    // Both sides may be sellers, so compare with the signed-in account.
    final mine = message.senderId == Supabase.instance.client.auth.currentUser?.id;
    final time = message.createdAt == null ? '' : DateFormat('h:mm a').format(message.createdAt!);
    final maxWidth = MediaQuery.of(context).size.width * 0.75;

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth > 420 ? 420 : maxWidth),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              if (message.product != null || message.productId != null)
                _ProductCard(card: message.product),
              if (message.order != null || message.orderId != null) _OrderCard(card: message.order),
              if (message.imageUrl != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: GestureDetector(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      fullscreenDialog: true,
                      builder: (_) => _PhotoView(url: message.imageUrl!),
                    )),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(width: 220, height: 220, child: _Img(url: message.imageUrl)),
                    ),
                  ),
                ),
              if (message.body != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: mine ? _yellow : Colors.white,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(18),
                      topRight: const Radius.circular(18),
                      bottomLeft: Radius.circular(mine ? 18 : 4),
                      bottomRight: Radius.circular(mine ? 4 : 18),
                    ),
                  ),
                  child: Text(message.body!,
                      style: const TextStyle(fontSize: 14.5, height: 1.4, color: _ink)),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 3, left: 4, right: 4),
                child: Text(time, style: const TextStyle(fontSize: 11, color: _muted)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  final ChatProductCard? card;
  const _ProductCard({required this.card});

  @override
  Widget build(BuildContext context) {
    final c = card;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: c == null
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SellerProductDetailsScreen(productId: c.id))),
          child: Container(
            width: 260,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _hairline),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(width: 52, height: 52, child: _Img(url: c?.imageUrl)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: c == null
                      ? const Text('Product no longer available', style: TextStyle(fontSize: 13, color: _muted))
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                            Text(c.priceLabel,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gold)),
                            Text('MOQ ${c.moq} ${c.unit ?? ''}'.trim(), style: const TextStyle(fontSize: 11.5, color: _muted)),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final ChatOrderCard? card;
  const _OrderCard({required this.card});

  @override
  Widget build(BuildContext context) {
    final c = card;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: c == null
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SellerOrderDetailsScreen(orderId: c.id))),
          child: Container(
            width: 260,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _hairline),
            ),
            child: c == null
                ? const Text('Order no longer available', style: TextStyle(fontSize: 13, color: _muted))
                : Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.orderNumber, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                            Text(c.status[0].toUpperCase() + c.status.substring(1),
                                style: const TextStyle(fontSize: 12.5, color: _muted)),
                          ],
                        ),
                      ),
                      Text(chatMoney(c.currency, c.total),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// The order card above the message box until it is sent.
class _AboutBar extends StatelessWidget {
  final ChatAttachment about;
  final VoidCallback onRemove;
  const _AboutBar({required this.about, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
      child: Row(
        children: [
          const Text('About', style: TextStyle(fontSize: 12, color: _muted)),
          const SizedBox(width: 8),
          Expanded(
            child: _OrderCard(card: about.order),
          ),
          IconButton(tooltip: 'Remove', onPressed: onRemove, icon: const Icon(Icons.close, size: 18)),
        ],
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;
  final VoidCallback onPhoto;

  const _Composer({required this.controller, required this.sending, required this.onSend, required this.onPhoto});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: _hairline)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            IconButton(
              tooltip: 'Send a photo',
              onPressed: sending ? null : onPhoto,
              icon: const Icon(Icons.photo_outlined, color: _ink),
            ),
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 5,
                maxLength: 2000,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: 'Message',
                  counterText: '',
                  isDense: true,
                  filled: true,
                  fillColor: _surface,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Material(
              color: _yellow,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: sending ? null : onSend,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: sending
                      ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send_rounded, size: 20, color: _ink, semanticLabel: 'Send'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoView extends StatelessWidget {
  final String url;
  const _PhotoView({required this.url});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        surfaceTintColor: Colors.black,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: InteractiveViewer(
        maxScale: 4,
        child: Center(
          child: Image.network(url,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  const Text('Could not load the photo.', style: TextStyle(color: Colors.white70))),
        ),
      ),
    );
  }
}


class _Img extends StatelessWidget {
  final String? url;
  const _Img({required this.url});

  @override
  Widget build(BuildContext context) {
    const placeholder = ColoredBox(color: _surface);
    if (url == null) return placeholder;
    return Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder);
  }
}

class _Initials extends StatelessWidget {
  final String name;
  final double size;
  const _Initials({super.key, required this.name, required this.size});

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final initials = parts.isEmpty
        ? '?'
        : parts.length == 1
            ? parts.first[0].toUpperCase()
            : '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: Color(0xFFFFF4C2), shape: BoxShape.circle),
      child: Text(initials, style: TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w800, color: _gold)),
    );
  }
}

/// Shared with the chat list.
class ChatInitials extends _Initials {
  const ChatInitials({super.key, required super.name, required super.size});
}
