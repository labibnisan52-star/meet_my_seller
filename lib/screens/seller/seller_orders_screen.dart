import 'dart:async';

import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/widgets/round_back_icon.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:meet_my_app_seller/models/seller_order.dart';
import 'package:meet_my_app_seller/screens/seller/create_order_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_order_details_screen.dart';
import 'package:meet_my_app_seller/services/order_service.dart';
import 'package:meet_my_app_seller/widgets/order/order_actions.dart';

const _kBg = Color(0xFFF5F6FA);
const _kYellow = Color(0xFFFADB2A);
const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kMuted = Color(0xFF94A3B8);
const _kBorder = Color(0xFFE5E7EB);
const _kDanger = Color(0xFFDC2626);

/// Colours for a status chip: (text, background).
(Color, Color) orderStatusColors(OrderStatus s) => switch (s) {
      OrderStatus.newOrder => (const Color(0xFF1D4ED8), const Color(0xFFEFF6FF)),
      OrderStatus.accepted => (const Color(0xFFB45309), const Color(0xFFFFFBEB)),
      OrderStatus.shipped => (const Color(0xFF6D28D9), const Color(0xFFF5F3FF)),
      OrderStatus.delivered => (const Color(0xFF047857), const Color(0xFFECFDF5)),
      OrderStatus.rejected || OrderStatus.cancelled => (const Color(0xFF475569), const Color(0xFFF1F5F9)),
    };

class OrderStatusChip extends StatelessWidget {
  final OrderStatus status;

  const OrderStatusChip(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = orderStatusColors(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(status.label, style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w700)),
    );
  }
}

/// Seller's Orders tab.
class SellerOrdersScreen extends StatefulWidget {
  const SellerOrdersScreen({super.key, this.initialTab = OrderTab.all});

  final OrderTab initialTab;

  @override
  State<SellerOrdersScreen> createState() => _SellerOrdersScreenState();
}

class _SellerOrdersScreenState extends State<SellerOrdersScreen> {
  static const int _pageSize = 30;

  final OrderService _service = OrderService();
  final ScrollController _scroll = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;

  late OrderTab _tab = widget.initialTab;
  List<SellerOrder> _orders = [];
  Map<String, int> _counts = {};
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  final Set<String> _busy = {};

  /// Ignores responses from requests made before the latest tab/search change.
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _reload();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 500) _loadMore();
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scroll.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _reload({bool silent = false}) async {
    final id = ++_requestId;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        _service.fetchOrders(tab: _tab, search: _searchCtrl.text, limit: _pageSize),
        _service.fetchCounts(),
      ]);
      if (!mounted || id != _requestId) return;
      final orders = results[0] as List<SellerOrder>;
      setState(() {
        _orders = orders;
        _counts = results[1] as Map<String, int>;
        _hasMore = orders.length == _pageSize;
        _error = null;
      });
    } catch (e) {
      if (!mounted || id != _requestId) return;
      if (silent && _orders.isNotEmpty) {
        _snack('Could not refresh: $e');
      } else {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final id = _requestId;
    setState(() => _loadingMore = true);
    try {
      final page = await _service.fetchOrders(
        tab: _tab,
        search: _searchCtrl.text,
        limit: _pageSize,
        offset: _orders.length,
      );
      if (!mounted || id != _requestId) return;
      setState(() {
        final known = _orders.map((o) => o.id).toSet();
        _orders = [..._orders, ...page.where((o) => !known.contains(o.id))];
        _hasMore = page.length == _pageSize;
      });
    } catch (_) {
      // Next scroll retries.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _onSearchChanged(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), _reload);
    setState(() {});
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _createOrder() async {
    final created = await Navigator.push<SellerOrder>(
      context,
      MaterialPageRoute(builder: (_) => const CreateOrderScreen()),
    );
    if (created == null || !mounted) return;
    _reload(silent: true);
    _openOrder(created);
  }

  Future<void> _openOrder(SellerOrder order) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SellerOrderDetailsScreen(orderId: order.id, initial: order)),
    );
    if (mounted) _reload(silent: true);
  }

  Future<void> _quickAction(SellerOrder order, Future<SellerOrder?> Function(SellerOrder) action) async {
    setState(() => _busy.add(order.id));
    final updated = await action(order);
    if (!mounted) return;
    setState(() => _busy.remove(order.id));
    if (updated != null) _reload(silent: true);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      body: Column(
        children: [
          _buildHeader(),
          _buildTabs(),
          Expanded(
            child: RefreshIndicator(
              color: _kYellow,
              onRefresh: () => _reload(silent: true),
              child: _buildList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      color: _kYellow,
      padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 12, 16, 14),
      child: Column(
        children: [
          Row(
            children: [
              if (Navigator.of(context).canPop()) ...[
                IconButton(
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const RoundBackIcon(),
                  padding: EdgeInsets.zero,
                ),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(
                  'Orders',
                  style: GoogleFonts.inter(fontSize: 22, fontWeight: FontWeight.w900, color: _kNavy, letterSpacing: -0.5),
                ),
              ),
              ElevatedButton.icon(
                onPressed: _createOrder,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('New order', style: TextStyle(fontWeight: FontWeight.w700)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kNavy,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search order number or buyer',
                hintStyle: const TextStyle(color: _kMuted, fontSize: 14),
                prefixIcon: const Icon(Icons.search, color: _kMuted, size: 20),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close, size: 18, color: _kMuted),
                        onPressed: () {
                          _searchCtrl.clear();
                          _reload();
                          setState(() {});
                        },
                      ),
                filled: true,
                fillColor: Colors.white,
                contentPadding: EdgeInsets.zero,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabs() {
    return Container(
      color: Colors.white,
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          for (final t in OrderTab.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(_counts.containsKey(t.countKey) ? '${t.label} ${_counts[t.countKey]}' : t.label),
                selected: _tab == t,
                showCheckmark: false,
                onSelected: (_) {
                  if (_tab == t) return;
                  setState(() => _tab = t);
                  _reload();
                },
                labelStyle: TextStyle(
                  color: _tab == t ? Colors.white : _kSlate,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
                selectedColor: _kNavy,
                backgroundColor: Colors.white,
                side: BorderSide(color: _tab == t ? _kNavy : _kBorder),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildList() {
    Widget fill(Widget child) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [Padding(padding: const EdgeInsets.only(top: 80), child: child)],
        );

    if (_loading) return fill(const Center(child: CircularProgressIndicator(color: _kYellow)));
    if (_error != null) {
      return fill(_Empty(
        icon: Icons.cloud_off_rounded,
        title: "Couldn't load orders",
        message: _error!,
        actionLabel: 'Try again',
        onAction: _reload,
      ));
    }
    if (_orders.isEmpty) {
      final searching = _searchCtrl.text.trim().isNotEmpty;
      return fill(_Empty(
        icon: Icons.receipt_long_outlined,
        title: searching ? 'No matching orders' : (_tab == OrderTab.all ? 'No orders yet' : 'No ${_tab.label.toLowerCase()} orders'),
        message: searching
            ? 'Try a different order number or buyer name.'
            : 'Orders from the buyer app appear here. Record a phone or WhatsApp deal with "New order".',
        actionLabel: searching || _tab != OrderTab.all ? null : 'New order',
        onAction: searching || _tab != OrderTab.all ? null : _createOrder,
      ));
    }

    return ListView.separated(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      itemCount: _orders.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        if (i == _orders.length) {
          return _loadingMore
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
                )
              : const SizedBox.shrink();
        }
        final order = _orders[i];
        final actions = OrderActions(context);
        return _OrderCard(
          order: order,
          busy: _busy.contains(order.id),
          onTap: () => _openOrder(order),
          onAccept: () => _quickAction(order, actions.accept),
          onReject: () => _quickAction(order, actions.reject),
          onShip: () => _quickAction(order, actions.ship),
          onDeliver: () => _quickAction(order, actions.deliver),
        );
      },
    );
  }
}

class _OrderCard extends StatelessWidget {
  final SellerOrder order;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onShip;
  final VoidCallback onDeliver;

  const _OrderCard({
    required this.order,
    required this.busy,
    required this.onTap,
    required this.onAccept,
    required this.onReject,
    required this.onShip,
    required this.onDeliver,
  });

  String get _itemsSummary {
    if (order.items.isEmpty) return '';
    final first = order.items.first;
    final name = first.variantLabel == null ? first.productName : '${first.productName} (${first.variantLabel})';
    final more = order.items.length - 1;
    return more > 0 ? '$name × ${first.quantity}  +$more more' : '$name × ${first.quantity}';
  }

  @override
  Widget build(BuildContext context) {
    final o = order;
    final cover = o.items.isNotEmpty ? o.items.first.imageUrl : null;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: o.status == OrderStatus.newOrder ? const Color(0xFFBFDBFE) : _kBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(o.orderNumber, style: const TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 14)),
                  const SizedBox(width: 8),
                  OrderStatusChip(o.status),
                  const SizedBox(width: 6),
                  if (o.isManual)
                    const Text('Manual', style: TextStyle(color: _kMuted, fontSize: 11, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text(DateFormat('d MMM').format(o.createdAt), style: const TextStyle(color: _kMuted, fontSize: 12)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: cover == null
                          ? const ColoredBox(color: Color(0xFFF1F5F9), child: Icon(Icons.inventory_2_outlined, color: _kMuted))
                          : Image.network(cover, fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFF1F5F9))),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          o.buyerCompany == null ? o.buyerName : '${o.buyerName} · ${o.buyerCompany}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy, fontSize: 13.5),
                        ),
                        const SizedBox(height: 3),
                        Text(_itemsSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _kSlate, fontSize: 12.5)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(o.money(o.total), style: const TextStyle(fontWeight: FontWeight.w900, color: _kNavy, fontSize: 15)),
                ],
              ),
              if (o.shipBy != null && (o.status == OrderStatus.newOrder || o.status == OrderStatus.accepted)) ...[
                const SizedBox(height: 10),
                Text(
                  '${o.isOverdue ? 'Overdue · ' : ''}Ship by ${DateFormat('d MMM yyyy').format(o.shipBy!)}',
                  style: TextStyle(
                    color: o.isOverdue ? _kDanger : _kSlate,
                    fontSize: 12,
                    fontWeight: o.isOverdue ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
              ..._buildActions(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildActions() {
    final buttons = <Widget>[];
    switch (order.status) {
      case OrderStatus.newOrder:
        buttons.addAll([
          Expanded(child: _ActionButton(label: 'Reject', onTap: onReject, outlined: true)),
          const SizedBox(width: 10),
          Expanded(child: _ActionButton(label: 'Accept', onTap: onAccept)),
        ]);
      case OrderStatus.accepted:
        buttons.add(Expanded(child: _ActionButton(label: 'Mark as shipped', onTap: onShip)));
      case OrderStatus.shipped:
        buttons.add(Expanded(child: _ActionButton(label: 'Mark as delivered', onTap: onDeliver)));
      default:
        return const [];
    }
    return [
      const SizedBox(height: 12),
      busy
          ? const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
          : Row(children: buttons),
    ];
  }
}

class _ActionButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool outlined;

  const _ActionButton({required this.label, required this.onTap, this.outlined = false});

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    const padding = EdgeInsets.symmetric(vertical: 10);
    return outlined
        ? OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              foregroundColor: _kNavy,
              side: const BorderSide(color: _kBorder),
              shape: shape,
              padding: padding,
            ),
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          )
        : FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(backgroundColor: _kYellow, foregroundColor: _kNavy, shape: shape, padding: padding),
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
          );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _Empty({required this.icon, required this.title, required this.message, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        children: [
          Icon(icon, size: 48, color: _kMuted),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: _kNavy)),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(color: _kSlate, fontSize: 13, height: 1.4)),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(backgroundColor: _kYellow, foregroundColor: _kNavy),
              child: Text(actionLabel!, style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ),
    );
  }
}
