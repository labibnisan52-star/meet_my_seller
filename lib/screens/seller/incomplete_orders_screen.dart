import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/models/incomplete_order.dart';
import 'package:meet_my_app_seller/services/order_service.dart';
import 'package:meet_my_app_seller/widgets/order/incomplete_order_card.dart';

const _kBg = Color(0xFFF6F4EF);
const _kYellow = Color(0xFFFADB2A);
const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);

/// Buyers who tapped "Order" in the buyer app but didn't place it.
class IncompleteOrdersScreen extends StatefulWidget {
  const IncompleteOrdersScreen({super.key});

  @override
  State<IncompleteOrdersScreen> createState() => _IncompleteOrdersScreenState();
}

class _IncompleteOrdersScreenState extends State<IncompleteOrdersScreen> {
  static const _pageSize = 30;

  final OrderService _service = OrderService();
  final ScrollController _scroll = ScrollController();

  List<IncompleteOrder> _items = [];
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  final Set<String> _busy = {};

  /// Set when something was dismissed, so the Dashboard can refresh.
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) _loadMore();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
    });
    try {
      final page = await _service.fetchIncomplete(limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _total = page.total;
      });
      // Opened: they're no longer "new" (the cards keep their New tag until
      // the next visit). Failure only means the count stays.
      if (page.newCount > 0) _service.markIncompleteSeen().catchError((_) {});
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || _items.length >= _total) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _service.fetchIncomplete(limit: _pageSize, offset: _items.length);
      if (!mounted) return;
      final seen = _items.map((e) => e.id).toSet();
      setState(() {
        _items = [..._items, ...page.items.where((e) => !seen.contains(e.id))];
        _total = page.total;
      });
    } catch (_) {
      // Scrolling again retries.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _dismiss(IncompleteOrder c) async {
    setState(() => _busy.add(c.id));
    try {
      await _service.dismissIncomplete(c.id);
      if (!mounted) return;
      setState(() {
        _items.removeWhere((e) => e.id == c.id);
        _total = (_total - 1).clamp(0, 1 << 30);
        _changed = true;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), behavior: SnackBarBehavior.floating),
        );
      }
    } finally {
      if (mounted) setState(() => _busy.remove(c.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        backgroundColor: _kBg,
        appBar: AppBar(
          backgroundColor: _kYellow,
          foregroundColor: _kNavy,
          elevation: 0,
          title: const Text('Incomplete orders', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: RefreshIndicator(color: _kNavy, onRefresh: _load, child: _buildBody()),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5, color: _kNavy));
    }
    if (_error != null && _items.isEmpty) {
      return _Message(
        title: "Couldn't load incomplete orders",
        body: _error!,
        action: OutlinedButton(onPressed: _load, child: const Text('Try again')),
      );
    }
    if (_items.isEmpty) {
      return const _Message(
        title: 'No incomplete orders',
        body: 'When a buyer opens checkout in the buyer app and leaves without placing the order, '
            'it shows up here so you can follow up.',
      );
    }
    return ListView.separated(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: _items.length + 2,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Text(
            '$_total ${_total == 1 ? 'buyer' : 'buyers'} started an order in the last 30 days and didn\'t finish. '
            'Tap a phone number or email to copy it.',
            style: const TextStyle(color: _kSlate, fontSize: 12.5),
          );
        }
        if (i == _items.length + 1) {
          return _loadingMore
              ? const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
              : const SizedBox.shrink();
        }
        final c = _items[i - 1];
        return IncompleteOrderCard(checkout: c, busy: _busy.contains(c.id), onDismiss: () => _dismiss(c));
      },
    );
  }
}

class _Message extends StatelessWidget {
  final String title;
  final String body;
  final Widget? action;
  const _Message({required this.title, required this.body, this.action});

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(32, 120, 32, 32),
      children: [
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 16)),
        const SizedBox(height: 6),
        Text(body, textAlign: TextAlign.center, style: const TextStyle(color: _kSlate, fontSize: 13)),
        if (action != null) ...[const SizedBox(height: 14), Center(child: action)],
      ],
    );
  }
}
