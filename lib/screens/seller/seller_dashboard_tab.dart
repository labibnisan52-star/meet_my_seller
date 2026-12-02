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
import 'package:meet_my_app_seller/screens/seller/seller_notifications_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_order_details_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_orders_screen.dart';
import 'package:meet_my_app_seller/services/order_service.dart';
import 'package:meet_my_app_seller/widgets/order/incomplete_order_card.dart';

// Palette for this screen.
const _kBg = Color(0xFFF6F4EF);
const _kHeader = Color(0xFFFADB2A);
const _kYellowSoft = Color(0xFFFEF6CA);
const _kInk = Color(0xFF1C1917);
const _kDark = Color(0xFF211F1C);
const _kTile = Color(0xFFF4F2ED);
const _kSub = Color(0xFF78716C);
const _kMuted = Color(0xFFA8A29E);
const _kLine = Color(0xFFEDEBE6);
const _kDanger = Color(0xFFDC2626);

class SellerDashboardTab extends StatefulWidget {
  /// Switches the bottom-nav tab (0 Dashboard … 5 Profile).
  final void Function(int index)? onNavigateTab;

  const SellerDashboardTab({super.key, this.onNavigateTab});

  @override
  State<SellerDashboardTab> createState() => _SellerDashboardTabState();
}

class _SellerDashboardTabState extends State<SellerDashboardTab> {
  final OrderService _service = OrderService();

  DashboardPeriod _period = DashboardPeriod.thisMonth();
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
      final summary = await _service.fetchSummary(_period);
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

  void _setPeriod(DashboardPeriod p) {
    setState(() => _period = p);
    _load();
  }

  Future<void> _choosePeriod(PeriodKind kind) async {
    final now = DateTime.now();
    final first = DateTime(now.year - 2, 1, 1);
    switch (kind) {
      case PeriodKind.today:
        _setPeriod(DashboardPeriod.today());
      case PeriodKind.month:
        _setPeriod(DashboardPeriod.thisMonth());
      case PeriodKind.day:
        final picked = await showDatePicker(
          context: context,
          initialDate: _period.kind == PeriodKind.day ? _period.from : now,
          firstDate: first,
          lastDate: now,
          helpText: 'Choose a date',
        );
        if (picked != null && mounted) _setPeriod(DashboardPeriod.day(picked));
      case PeriodKind.custom:
        final picked = await showDateRangePicker(
          context: context,
          firstDate: first,
          lastDate: now,
          initialDateRange: _period.kind == PeriodKind.custom
              ? DateTimeRange(start: _period.from, end: _period.to)
              : null,
          helpText: 'Choose a date range',
        );
        if (picked != null && mounted) _setPeriod(DashboardPeriod.custom(picked.start, picked.end));
    }
  }

  /// Opens the Orders page (all order management) on [tab].
  Future<void> _openOrders(OrderTab tab) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SellerOrdersScreen(initialTab: tab)),
    );
    if (mounted) _load(silent: true);
  }

  Future<void> _openOrder(SellerOrder o) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SellerOrderDetailsScreen(orderId: o.id, initial: o)),
    );
    if (mounted) _load(silent: true);
  }

  Future<void> _openIncomplete() async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const IncompleteOrdersScreen()),
    );
    if (mounted && changed == true) _loadIncomplete();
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
        color: _kInk,
        onRefresh: () => _load(silent: true),
        child: ListView(
          padding: EdgeInsets.zero,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const _Header(),
            Transform.translate(
              offset: const Offset(0, -36),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPeriodCard(s),
        if (s != null) ...[
          const SizedBox(height: 12),
          _buildAttention(s),
          const SizedBox(height: 12),
          _buildQuickActions(),
          const SizedBox(height: 24),
          _buildIncomplete(),
          _buildRecent(s),
        ],
      ],
    );
  }

  // ── Period figures ─────────────────────────────────────────────────────────

  Widget _buildPeriodCard(OrderSummary? s) {
    return _Card(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PeriodTabs(selected: _period.kind, onSelect: _choosePeriod),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
            child: Row(
              children: [
                const Icon(Icons.calendar_today_outlined, size: 13, color: _kSub),
                const SizedBox(width: 6),
                Text(_period.label, style: const TextStyle(color: _kSub, fontSize: 12.5)),
              ],
            ),
          ),
          if (s == null)
            SizedBox(
              height: 200,
              child: Center(
                child: _loading
                    ? const CircularProgressIndicator(strokeWidth: 2.5, color: _kInk)
                    : _ErrorView(message: _error ?? 'Something went wrong', onRetry: _load),
              ),
            )
          else
            AnimatedOpacity(
              opacity: _loading ? 0.45 : 1,
              duration: const Duration(milliseconds: 150),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _Stat(
                          label: 'Order value',
                          value: formatAmounts(s.orderValue),
                          hint: 'Orders received',
                          dark: true,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: _Stat(label: 'Orders received', value: '${s.ordersReceived}')),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _Stat(
                          label: 'Delivered',
                          value: formatAmounts(s.deliveredValue),
                          hint: '${s.delivered} ${s.delivered == 1 ? 'order' : 'orders'}',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Stat(
                          label: 'Rejected / cancelled',
                          value: '${s.cancelled}',
                          valueColor: s.cancelled > 0 ? _kDanger : _kInk,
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
    final rows = [
      _AttentionRow(
        count: s.newOrders,
        label: 'New',
        sub: 'Waiting for you to accept',
        onTap: () => _openOrders(OrderTab.newOrders),
      ),
      _AttentionRow(
        count: s.toShip,
        label: 'To ship',
        sub: s.overdue > 0 ? '${s.overdue} past ship-by date' : 'Accepted, not shipped',
        subColor: s.overdue > 0 ? _kDanger : null,
        onTap: () => _openOrders(OrderTab.accepted),
      ),
      _AttentionRow(
        count: s.inTransit,
        label: 'In transit',
        sub: 'Shipped, not delivered',
        onTap: () => _openOrders(OrderTab.shipped),
      ),
    ];
    return _Card(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Needs your attention',
              style: TextStyle(fontWeight: FontWeight.w700, color: _kInk, fontSize: 15)),
          const SizedBox(height: 4),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: _kLine),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _buildQuickActions() {
    return Row(
      children: [
        Expanded(child: _QuickAction(icon: Icons.add, label: 'Add product', onTap: _addProduct)),
        const SizedBox(width: 8),
        Expanded(
          child: _QuickAction(
            icon: Icons.shopping_cart_outlined,
            label: 'Orders',
            onTap: () => _openOrders(OrderTab.all),
          ),
        ),
        const SizedBox(width: 8),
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
          _SectionTitle(
            title: page == null || page.total == 0 ? 'Incomplete orders' : 'Incomplete orders (${page.total})',
            onSeeAll: page != null && page.total > 0 ? _openIncomplete : null,
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(2, 2, 2, 10),
            child: Text("Buyers who tapped Order but didn't place it",
                style: TextStyle(color: _kSub, fontSize: 12.5)),
          ),
          if (page == null)
            _Card(
              child: Row(
                children: [
                  const Expanded(
                    child: Text("Couldn't load incomplete orders", style: TextStyle(color: _kSub, fontSize: 13)),
                  ),
                  TextButton(onPressed: _loadIncomplete, child: const Text('Retry')),
                ],
              ),
            )
          else if (page.items.isEmpty)
            const _Card(child: Text('None right now.', style: TextStyle(color: _kSub, fontSize: 13)))
          else
            for (final c in page.items) ...[
              IncompleteOrderCard(checkout: c, onTap: _openIncomplete),
              const SizedBox(height: 8),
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
        _SectionTitle(
          title: 'Recent orders',
          onSeeAll: s.recent.isNotEmpty ? () => _openOrders(OrderTab.all) : null,
        ),
        const SizedBox(height: 10),
        if (s.recent.isEmpty)
          _Card(
            child: Column(
              children: [
                const Text('No orders yet', style: TextStyle(fontWeight: FontWeight.w700, color: _kInk)),
                const SizedBox(height: 4),
                const Text(
                  'Orders from buyers appear here. Deals made by phone or WhatsApp can be added with "New order".',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _kSub, fontSize: 13),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _newOrder,
                  style: OutlinedButton.styleFrom(foregroundColor: _kInk, side: const BorderSide(color: _kLine)),
                  child: const Text('New order'),
                ),
              ],
            ),
          )
        else
          for (final o in s.recent) ...[
            _RecentOrderRow(order: o, onTap: () => _openOrder(o)),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header();

  /// The logo file is yellow on transparent, which would vanish on the yellow
  /// header: recolour yellow → ink and the white "my" → yellow.
  static const _logoOnYellow = ColorFilter.matrix(<double>[
    // Uses the blue channel: 0 in the yellow parts → ink #1C1917,
    // 255 in the white "my" → brand yellow #FADB2A.
    0, 0, 222 / 255, 0, 28, //
    0, 0, 194 / 255, 0, 25, //
    0, 0, 19 / 255, 0, 23, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final seller = context.watch<AuthProvider>().seller;
    String? clean(String? v) => (v?.trim().isNotEmpty ?? false) ? v!.trim() : null;
    final name = clean(seller?.companyName) ?? clean(seller?.contactName);
    final unread = context.watch<NotificationProvider>().unreadCount;

    return Container(
      color: _kHeader,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 56),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ColorFiltered(
                    colorFilter: _logoOnYellow,
                    child: Image.asset(
                      'assets/images/logo.png',
                      height: 36,
                      filterQuality: FilterQuality.high,
                      semanticLabel: 'MeetMyProduct',
                    ),
                  ),
                  const Spacer(),
                  Material(
                    color: Colors.white.withValues(alpha: 0.55),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'Notifications',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const SellerNotificationsScreen()),
                      ),
                      icon: Badge(
                        isLabelVisible: unread > 0,
                        backgroundColor: _kDanger,
                        label: Text(unread > 99 ? '99+' : '$unread'),
                        child: const Icon(Icons.notifications_none_rounded, color: _kInk, size: 22),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                name == null ? 'Welcome back' : 'Welcome back, $name',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _kInk, fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.6),
              ),
              const SizedBox(height: 2),
              Text(
                DateFormat('EEEE, d MMMM').format(DateTime.now()),
                style: const TextStyle(color: _kInk, fontSize: 13.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PeriodTabs extends StatelessWidget {
  final PeriodKind selected;
  final ValueChanged<PeriodKind> onSelect;
  const _PeriodTabs({required this.selected, required this.onSelect});

  static const _labels = {
    PeriodKind.today: 'Today',
    PeriodKind.month: 'This month',
    PeriodKind.day: 'Specific date',
    PeriodKind.custom: 'Custom range',
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: _kTile, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          for (final k in PeriodKind.values)
            Expanded(
              child: Semantics(
                selected: k == selected,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(k),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                    decoration: BoxDecoration(
                      color: k == selected ? _kHeader : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _labels[k]!,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: k == selected ? _kInk : _kSub,
                          fontWeight: k == selected ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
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
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: child,
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final String? hint;
  final bool dark;
  final Color valueColor;

  const _Stat({required this.label, required this.value, this.hint, this.dark = false, this.valueColor = _kInk});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 96,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: dark ? _kDark : _kTile, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: dark ? Colors.white : _kSub, fontSize: 12, fontWeight: FontWeight.w500)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                color: dark ? _kHeader : valueColor,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
          ),
          const Spacer(),
          if (hint != null)
            Text(hint!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: dark ? Colors.white70 : _kSub, fontSize: 11)),
        ],
      ),
    );
  }
}

class _AttentionRow extends StatelessWidget {
  final int count;
  final String label;
  final String sub;
  final Color? subColor;
  final VoidCallback onTap;

  const _AttentionRow({required this.count, required this.label, required this.sub, this.subColor, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final active = count > 0;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? _kHeader : _kTile,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '$count',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: active ? _kInk : _kMuted),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: _kInk)),
                  Text(sub,
                      style: TextStyle(
                        fontSize: 12,
                        color: subColor ?? _kSub,
                        fontWeight: subColor != null ? FontWeight.w600 : FontWeight.w400,
                      )),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: _kMuted),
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
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: _kYellowSoft, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: _kInk, size: 19),
              ),
              const SizedBox(height: 10),
              Text(label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _kInk, fontSize: 12.5, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final VoidCallback? onSeeAll;
  const _SectionTitle({required this.title, this.onSeeAll});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, color: _kInk, fontSize: 16.5)),
          ),
          if (onSeeAll != null)
            InkWell(
              onTap: onSeeAll,
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  'See all',
                  style: TextStyle(
                    color: _kInk,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final OrderStatus status;
  const _StatusPill(this.status);

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = status == OrderStatus.newOrder ? (_kInk, _kYellowSoft) : orderStatusColors(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(status.label, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w600)),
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
    final itemsText = first == null ? '' : '${first.productName} × ${first.quantity}${more > 0 ? ' · +$more more' : ''}';
    const placeholder = ColoredBox(color: Color(0xFFF5F5F4));
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 46,
                  height: 46,
                  child: first?.imageUrl == null
                      ? placeholder
                      : Image.network(first!.imageUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder),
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
                            style: const TextStyle(fontWeight: FontWeight.w700, color: _kInk, fontSize: 14),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _StatusPill(o.status),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text('${o.orderNumber} · ${DateFormat('d MMM').format(o.createdAt)}',
                        style: const TextStyle(color: _kSub, fontSize: 12)),
                    if (itemsText.isNotEmpty)
                      Text(itemsText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: _kSub, fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(o.money(o.total), style: const TextStyle(fontWeight: FontWeight.w800, color: _kInk, fontSize: 15)),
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
          const Text("Couldn't load your dashboard", style: TextStyle(fontWeight: FontWeight.w700, color: _kInk)),
          const SizedBox(height: 4),
          Text(message,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: _kSub, fontSize: 12.5)),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
