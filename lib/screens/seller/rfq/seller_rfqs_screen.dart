import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:meet_my_app_seller/models/rfq.dart';
import 'package:meet_my_app_seller/screens/seller/chat/seller_chat_screen.dart';
import 'package:meet_my_app_seller/services/rfq_service.dart';

const Color _ink = Color(0xFF0F172A);
const Color _yellow = Color(0xFFFADB2A);
const Color _bg = Color(0xFFF6F4EF);
const Color _line = Color(0xFFEDEBE6);
const Color _sub = Color(0xFF78716C);
const Color _gold = Color(0xFF6D5100);

/// All buyers' open requests for quotation; ones in a category this store
/// sells are marked. The seller replies by chat.
class SellerRfqsScreen extends StatefulWidget {
  const SellerRfqsScreen({super.key});

  @override
  State<SellerRfqsScreen> createState() => _SellerRfqsScreenState();
}

class _SellerRfqsScreenState extends State<SellerRfqsScreen> {
  final _service = RfqService();
  RfqPage? _page;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final page = await _service.list(limit: 100);
      if (mounted) {
        setState(() {
          // Keep the first visit's "seen" time so New tags stay on refresh.
          _page = _page == null ? page : RfqPage(page.categories, page.items, seenAt: _page!.seenAt);
          _error = null;
        });
      }
      // Opened: nothing is new on the Dashboard any more. Failure only means
      // the count stays.
      _service.markSeen().catchError((_) {});
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    Widget body;
    if (page == null && _error == null) {
      body = const Center(child: CircularProgressIndicator(color: _yellow));
    } else if (page == null) {
      body = _Message(
        icon: Icons.cloud_off_rounded,
        title: "Couldn't load RFQs",
        text: _error!,
        action: TextButton(onPressed: _load, child: const Text('Try again')),
      );
    } else if (page.items.isEmpty) {
      body = RefreshIndicator(
        color: _yellow,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 60),
            const _Message(
              icon: Icons.request_quote_outlined,
              title: 'No RFQs right now',
              text: 'When buyers ask for quotes, their requests show up here.',
            ),
          ],
        ),
      );
    } else {
      body = RefreshIndicator(
        color: _yellow,
        onRefresh: _load,
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          itemCount: page.items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, i) => _RfqCard(
            rfq: page.items[i],
            matches: page.categories.contains(page.items[i].category),
            isNew: page.isNew(page.items[i]),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _yellow,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _ink,
        title: const Text('RFQ', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: body,
    );
  }
}

String _money(num v) => NumberFormat('#,##0.##').format(v);

class _RfqCard extends StatelessWidget {
  final Rfq rfq;

  /// In a category this store sells.
  final bool matches;

  /// Posted since the seller last opened this screen.
  final bool isNew;
  const _RfqCard({required this.rfq, required this.matches, required this.isNew});

  @override
  Widget build(BuildContext context) {
    final who = rfq.buyerName ?? 'A buyer';
    final when = rfq.createdAt == null ? '' : ' · ${DateFormat('d MMM').format(rfq.createdAt!)}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: rfq.imageUrl == null ? null : () => _showPhoto(context, rfq.imageUrl!),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 80,
                    height: 80,
                    child: rfq.imageUrl == null
                        ? const ColoredBox(color: _bg, child: Icon(Icons.image_outlined, color: _sub))
                        : Image.network(rfq.imageUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const ColoredBox(color: _bg, child: Icon(Icons.image_outlined, color: _sub))),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(rfq.productName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: _ink)),
                        ),
                        if (isNew)
                          Container(
                            margin: const EdgeInsets.only(left: 6, top: 1),
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Text('New',
                                style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text('${rfq.category}$when', style: const TextStyle(fontSize: 12.5, color: _sub)),
                    if (matches)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text('Matches your products',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1E6B4A))),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _Fact('${_money(rfq.quantity)} pcs'),
                        _Fact('Target ৳ ${_money(rfq.targetPrice)} / pc'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text('By $who', style: const TextStyle(fontSize: 12.5, color: _sub)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            child: FilledButton.icon(
              onPressed: () => openChatFromRfq(
                context,
                rfqId: rfq.id,
                draft: 'Hi, about your request for ${_money(rfq.quantity)} pcs of ${rfq.productName}: ',
              ),
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
              label: const Text('Send offer', style: TextStyle(fontWeight: FontWeight.w700)),
              style: FilledButton.styleFrom(
                backgroundColor: _yellow,
                foregroundColor: _ink,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showPhoto(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: GestureDetector(
          onTap: () => Navigator.pop(ctx),
          child: InteractiveViewer(child: Image.network(url, fit: BoxFit.contain)),
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  final String text;
  const _Fact(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: const Color(0xFFFFF8DC), borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _gold)),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  final Widget? action;
  const _Message({required this.icon, required this.title, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 46, color: const Color(0xFF94A3B8)),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: _ink)),
            const SizedBox(height: 6),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(color: _sub, height: 1.45)),
            if (action != null) ...[const SizedBox(height: 10), action!],
          ],
        ),
      ),
    );
  }
}
