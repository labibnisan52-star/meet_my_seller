import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:meet_my_app_seller/models/incomplete_order.dart';
import 'package:meet_my_app_seller/models/seller_order.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/providers/notification_provider.dart';
import 'package:meet_my_app_seller/screens/seller/create_order_screen.dart';
import 'package:meet_my_app_seller/screens/seller/incomplete_orders_screen.dart';
import 'package:meet_my_app_seller/screens/seller/profile/seller_store_page.dart';
import 'package:meet_my_app_seller/screens/seller/seller_add_product_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_order_details_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_orders_screen.dart';
import 'package:meet_my_app_seller/services/order_service.dart';
import 'package:meet_my_app_seller/widgets/order/incomplete_order_card.dart';

const _kBg = Color(0xFFF5F6FA);
const _kYellow = Color(0xFFF5BA00);
const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kMuted = Color(0xFF94A3B8);
const _kBorder = Color(0xFFE5E7EB);
const _kDanger = Color(0xFFDC2626);

class SellerDashboardTab extends StatefulWidget {
  /// Switches the bottom-nav tab (0 Dashboard … 5 Profile).
  final void Function(int index)? onNavigateTab;

  /// Opens the Orders tab on a given sub-tab.
  final void Function(OrderTab tab)? onOpenOrders;

  const SellerDashboardTab({super.key, this.onNavigateTab, this.onOpenOrders});

  @override
  State<SellerDashboardTab> createState() => _SellerDashboardTabState();
}

class _SellerDashboardTabState extends State<SellerDashboardTab> {
  final OrderService _service = OrderService();

  SummaryRange _range = SummaryRange.month;
  OrderSummary? _summary;
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  // Loaded separately so a problem here never blocks the rest of the dashboard.
  IncompletePage? _incomplete;
  String? _incompleteError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _loadIncomplete() async {
    try {
      final page = await _service.fetchIncomplete(limit: 3);
      if (mounted) {
        setState(() {
          _incomplete = page;
          _incompleteError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _incompleteError = e.toString());
    }
  }

  Future<void> _openIncomplete() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const IncompleteOrdersScreen()),
    );
    if (mounted && changed == true) _loadIncomplete();
  }

  Future<void> _load({bool silent = false}) async {
    final id = ++_requestId;
    if (silent || _incomplete == null) _loadIncomplete();
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final summary = await _service.fetchSummary(_range);
      if (!mounted || id != _requestId) return;
      setState(() {
        _summary = summary;
        _error = null;
      });
    } catch (e) {
      if (!mounted || id != _requestId) return;
      if (silent && _summary != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not refresh: $e'), behavior: SnackBarBehavior.floating),
        );
      } else {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  void _setRange(SummaryRange r) {
    if (r == _range) return;
    setState(() => _range = r);
    _load();
  }

  void _openOrders(OrderTab tab) {
    if (widget.onOpenOrders != null) {
      widget.onOpenOrders!(tab);
    } else {
      widget.onNavigateTab?.call(3);
    }
  }

  Future<void> _openOrder(SellerOrder o) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SellerOrderDetailsScreen(orderId: o.id, initial: o)),
    );
    if (mounted) _load(silent: true);
  }

  Future<void> _newOrder() async {
    final created = await Navigator.push<SellerOrder>(
      context,
      MaterialPageRoute(builder: (_) => const CreateOrderScreen()),
    );
    if (!mounted) return;
    _load(silent: true);
    if (created != null) await _openOrder(created);
  }

  Future<void> _addProduct() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const SellerAddProductScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      body: RefreshIndicator(
        color: _kNavy,
        onRefresh: () => _load(silent: true),
        child: ListView(
          padding: EdgeInsets.zero,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            _Header(onTapStore: () => openStorePreview(context)),
            Transform.translate(
              offset: const Offset(0, -28),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _buildBody(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    final s = _summary;
    if (s == null) {
      return _Card(
        child: SizedBox(
          height: 180,
          child: Center(
            child: _loading
                ? const CircularProgressIndicator(strokeWidth: 2.5, color: _kNavy)
                : _ErrorView(message: _error ?? 'Something went wrong', onRetry: _load),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPeriodCard(s),
        const SizedBox(height: 16),
        _buildAttention(s),
        const SizedBox(height: 16),
        _buildQuickActions(),
        const SizedBox(height: 24),
        _buildIncomplete(),
        _buildRecent(s),
        const SizedBox(height: 8),
      ],
    );
  }

  // ── Period figures ─────────────────────────────────────────────────────────

  Widget _buildPeriodCard(OrderSummary s) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final r in SummaryRange.values) ...[
                  ChoiceChip(
                    label: Text(r.label),
                    selected: r == _range,
                    onSelected: (_) => _setRange(r),
                    showCheckmark: false,
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: r == _range ? _kNavy : _kSlate,
                    ),
                    selectedColor: _kYellow.withValues(alpha: 0.25),
                    backgroundColor: Colors.white,
                    side: BorderSide(color: r == _range ? _kYellow : _kBorder),
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          AnimatedOpacity(
            opacity: _loading ? 0.4 : 1,
            duration: const Duration(milliseconds: 150),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _Stat(
                        label: 'Order value',
                        value: formatAmounts(s.orderValue),
                        hint: 'Orders received, excl. cancelled',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Stat(label: 'Orders received', value: '${s.ordersReceived}'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _Stat(
                        label: 'Delivered',
                        value: formatAmounts(s.deliveredValue),
                        hint: '${s.delivered} ${s.delivered == 1 ? 'order' : 'orders'}',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Stat(
                        label: 'Rejected / cancelled',
                        value: '${s.cancelled}',
                        valueColor: s.cancelled > 0 ? _kDanger : _kNavy,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Needs action (always current) ──────────────────────────────────────────

  Widget _buildAttention(OrderSummary s) {
    final tiles = <Widget>[
      _ActionTile(
        count: s.newOrders,
        label: 'New',
        sub: 'Waiting for you to accept',
        onTap: () => _openOrders(OrderTab.newOrders),
      ),
      _ActionTile(
        count: s.toShip,
        label: 'To ship',
        sub: s.overdue > 0 ? '${s.overdue} overdue' : 'Accepted, not shipped',
        subColor: s.overdue > 0 ? _kDanger : null,
        onTap: () => _openOrders(OrderTab.accepted),
      ),
      _ActionTile(
        count: s.inTransit,
        label: 'In transit',
        sub: 'Shipped, not delivered',
        onTap: () => _openOrders(OrderTab.shipped),
      ),
    ];
    return _Card(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Needs your attention',
              style: TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 15)),
          if (!s.needsAction)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Nothing waiting. Open orders will show up here.',
                  style: TextStyle(color: _kSlate, fontSize: 13)),
            )
          else ...[
            const SizedBox(height: 4),
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: _kBorder),
              tiles[i],
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildQuickActions() {
    return Row(
      children: [
        Expanded(child: _QuickAction(icon: Icons.add, label: 'Add product', onTap: _addProduct)),
        const SizedBox(width: 10),
        Expanded(child: _QuickAction(icon: Icons.receipt_long_outlined, label: 'New order', onTap: _newOrder)),
        const SizedBox(width: 10),
        Expanded(
          child: _QuickAction(
            icon: Icons.storefront_outlined,
            label: 'View store',
            onTap: () => openStorePreview(context),
          ),
        ),
      ],
    );
  }

  // ── Incomplete orders ──────────────────────────────────────────────────────

  Widget _buildIncomplete() {
    final page = _incomplete;
    if (page == null && _incompleteError == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                page == null || page.total == 0 ? 'Incomplete orders' : 'Incomplete orders (${page.total})',
                style: const TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 17),
              ),
              const Spacer(),
              if (page != null && page.total > 0)
                TextButton(
                  onPressed: _openIncomplete,
                  child: const Text('See all', style: TextStyle(color: _kNavy, fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          const Text('Buyers who tapped Order but didn\'t place it',
              style: TextStyle(color: _kSlate, fontSize: 12.5)),
          const SizedBox(height: 10),
          if (page == null)
            _Card(
              child: Row(
                children: [
                  const Expanded(
                    child: Text("Couldn't load incomplete orders",
                        style: TextStyle(color: _kSlate, fontSize: 13)),
                  ),
                  TextButton(onPressed: _loadIncomplete, child: const Text('Retry')),
                ],
              ),
            )
          else if (page.items.isEmpty)
            const _Card(
              child: Text('None right now.', style: TextStyle(color: _kSlate, fontSize: 13)),
            )
          else
            for (final c in page.items) ...[
              GestureDetector(onTap: _openIncomplete, child: IncompleteOrderCard(checkout: c)),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  // ── Recent orders ──────────────────────────────────────────────────────────

  Widget _buildRecent(OrderSummary s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text('Recent orders',
                style: TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 17)),
            const Spacer(),
            if (s.recent.isNotEmpty)
              TextButton(
                onPressed: () => _openOrders(OrderTab.all),
                child: const Text('See all', style: TextStyle(color: _kNavy, fontWeight: FontWeight.w600)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (s.recent.isEmpty)
          _Card(
            child: Column(
              children: [
                const Text('No orders yet', style: TextStyle(fontWeight: FontWeight.w700, color: _kNavy)),
                const SizedBox(height: 4),
                const Text(
                  'Orders from buyers appear here. Deals made by phone or WhatsApp can be added with "New order".',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _kSlate, fontSize: 13),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _newOrder,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _kNavy,
                    side: const BorderSide(color: _kBorder),
                  ),
                  child: const Text('New order'),
                ),
              ],
            ),
          )
        else
          for (final o in s.recent) ...[
            _RecentOrderRow(order: o, onTap: () => _openOrder(o)),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  final VoidCallback onTapStore;
  const _Header({required this.onTapStore});

  @override
  Widget build(BuildContext context) {
    final seller = context.watch<AuthProvider>().seller;
    final name = (seller?.companyName?.trim().isNotEmpty ?? false)
        ? seller!.companyName!.trim()
        : (seller?.contactName?.trim().isNotEmpty ?? false)
            ? seller!.contactName!.trim()
            : null;
    final unread = context.watch<NotificationProvider>().unreadCount;

    return Container(
      color: _kYellow,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('MeetMyProduct',
                      style: TextStyle(color: _kNavy, fontSize: 16, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.notifications_none_rounded, color: _kNavy, size: 24),
                      if (unread > 0)
                        Positioned(
                          right: -4,
                          top: -4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(color: _kDanger, borderRadius: BorderRadius.circular(10)),
                            child: Text('$unread',
                                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 20),
              GestureDetector(
                onTap: onTapStore,
                child: Text(
                  name == null ? 'Welcome back' : 'Welcome back, $name',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _kNavy,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                DateFormat('EEEE, d MMMM').format(DateTime.now()),
                style: const TextStyle(color: _kNavy, fontSize: 13.5, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const _Card({required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorder),
      ),
      child: child,
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final String? hint;
  final Color valueColor;

  const _Stat({required this.label, required this.value, this.hint, this.valueColor = _kNavy});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: _kSlate, fontSize: 12, fontWeight: FontWeight.w500)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: TextStyle(color: valueColor, fontSize: 19, fontWeight: FontWeight.w900, letterSpacing: -0.3)),
          ),
          if (hint != null) ...[
            const SizedBox(height: 2),
            Text(hint!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _kMuted, fontSize: 11)),
          ],
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  final int count;
  final String label;
  final String sub;
  final Color? subColor;
  final VoidCallback onTap;

  const _ActionTile({
    required this.count,
    required this.label,
    required this.sub,
    this.subColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final active = count > 0;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: active ? _kNavy : _kMuted,
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 14, color: active ? _kNavy : _kSlate)),
                  Text(sub,
                      style: TextStyle(
                        fontSize: 12,
                        color: subColor ?? _kSlate,
                        fontWeight: subColor != null ? FontWeight.w700 : FontWeight.w400,
                      )),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: _kMuted),
          ],
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickAction({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _kBorder),
          ),
          child: Column(
            children: [
              Icon(icon, color: _kNavy, size: 22),
              const SizedBox(height: 6),
              Text(label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: _kNavy, fontSize: 12.5, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentOrderRow extends StatelessWidget {
  final SellerOrder order;
  final VoidCallback onTap;
  const _RecentOrderRow({required this.order, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final o = order;
    final first = o.items.isNotEmpty ? o.items.first : null;
    final more = o.items.length - 1;
    final itemsText = first == null
        ? ''
        : '${first.productName} × ${first.quantity}${more > 0 ? '  +$more more' : ''}';
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _kBorder),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: first?.imageUrl == null
                      ? const ColoredBox(
                          color: Color(0xFFF1F5F9), child: Icon(Icons.inventory_2_outlined, color: _kMuted, size: 20))
                      : Image.network(first!.imageUrl!,
                          fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFF1F5F9))),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            o.buyerCompany ?? o.buyerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy, fontSize: 13.5),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OrderStatusChip(o.status),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${o.orderNumber} · ${DateFormat('d MMM').format(o.createdAt)}',
                      style: const TextStyle(color: _kMuted, fontSize: 11.5),
                    ),
                    if (itemsText.isNotEmpty)
                      Text(itemsText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _kSlate, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(o.money(o.total),
                  style: const TextStyle(fontWeight: FontWeight.w900, color: _kNavy, fontSize: 14.5)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text("Couldn't load your dashboard",
              style: TextStyle(fontWeight: FontWeight.w700, color: _kNavy)),
          const SizedBox(height: 4),
          Text(message,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _kSlate, fontSize: 12.5)),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
