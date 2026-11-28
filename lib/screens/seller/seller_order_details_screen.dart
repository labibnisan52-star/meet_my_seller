import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:meet_my_app_seller/models/chat.dart';
import 'package:meet_my_app_seller/models/seller_order.dart';
import 'package:meet_my_app_seller/screens/seller/chat/seller_chat_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_orders_screen.dart' show OrderStatusChip;
import 'package:meet_my_app_seller/services/order_service.dart';
import 'package:meet_my_app_seller/widgets/order/order_actions.dart';

const _kBg = Color(0xFFF5F6FA);
const _kYellow = Color(0xFFFADB2A);
const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kMuted = Color(0xFF94A3B8);
const _kBorder = Color(0xFFE5E7EB);
const _kDanger = Color(0xFFDC2626);
const _kGreen = Color(0xFF059669);

final _dateTime = DateFormat('d MMM yyyy, h:mm a');
final _date = DateFormat('d MMM yyyy');

class SellerOrderDetailsScreen extends StatefulWidget {
  final String orderId;

  /// Shown immediately while the full order loads.
  final SellerOrder? initial;

  const SellerOrderDetailsScreen({super.key, required this.orderId, this.initial});

  @override
  State<SellerOrderDetailsScreen> createState() => _SellerOrderDetailsScreenState();
}

class _SellerOrderDetailsScreenState extends State<SellerOrderDetailsScreen> {
  final OrderService _service = OrderService();

  SellerOrder? _order;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _order = widget.initial;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final order = await _service.fetchOrder(widget.orderId);
      if (mounted) setState(() => _order = order);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _runAction(Future<SellerOrder?> Function(SellerOrder) action) async {
    final order = _order;
    if (order == null || _busy) return;
    setState(() => _busy = true);
    final updated = await action(order);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (updated != null) _order = updated;
    });
  }

  Future<void> _editMoney(SellerOrder order) async {
    String fmt(double v) => v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2);
    final delivery = TextEditingController(text: fmt(order.deliveryCharge));
    final discount = TextEditingController(text: fmt(order.discount));
    final symbol = currencySymbol(order.currency);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delivery & discount'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: delivery,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Delivery charge', prefixText: '$symbol '),
            ),
            TextField(
              controller: discount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: 'Discount', prefixText: '$symbol '),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _kYellow, foregroundColor: _kNavy),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final d = double.tryParse(delivery.text.trim().isEmpty ? '0' : delivery.text.trim());
    final x = double.tryParse(discount.text.trim().isEmpty ? '0' : discount.text.trim());
    if (d == null || x == null || d < 0 || x < 0) {
      _snack('Enter amounts of 0 or more');
      return;
    }
    await _save(() => _service.updateOrder(order.id, deliveryCharge: d, discount: x), 'Amounts updated');
  }

  Future<void> _editNotes(SellerOrder order) async {
    final ctrl = TextEditingController(text: order.sellerNotes ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Private notes'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          maxLength: 2000,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Only you can see these notes'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _kYellow, foregroundColor: _kNavy),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _save(() => _service.updateOrder(order.id, sellerNotes: ctrl.text.trim()), 'Notes saved');
  }

  Future<void> _save(Future<SellerOrder> Function() call, String done) async {
    setState(() => _busy = true);
    try {
      final updated = await call();
      if (!mounted) return;
      setState(() => _order = updated);
      _snack(done);
    } catch (e) {
      if (mounted) _snack(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final order = _order;
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kYellow,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _kNavy,
        title: Text(order?.orderNumber ?? 'Order', style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (order != null)
            Padding(padding: const EdgeInsets.only(right: 16), child: Center(child: OrderStatusChip(order.status))),
        ],
      ),
      body: order == null
          ? Center(
              child: _loading
                  ? const CircularProgressIndicator(color: _kYellow)
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error ?? 'Order not found', style: const TextStyle(color: _kSlate)),
                        TextButton(onPressed: _load, child: const Text('Try again')),
                      ],
                    ),
            )
          : RefreshIndicator(
              color: _kYellow,
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                children: [
                  _buildProgress(order),
                  _buildBuyer(order),
                  _buildItems(order),
                  _buildPayment(order),
                  if (order.status != OrderStatus.newOrder || order.shipBy != null) _buildShipping(order),
                  _buildNotes(order),
                ],
              ),
            ),
      bottomNavigationBar: order == null ? null : _buildActionBar(order),
    );
  }

  Widget _buildProgress(SellerOrder o) {
    if (o.status.isClosed) {
      final rejected = o.status == OrderStatus.rejected;
      final when = rejected ? o.rejectedAt : o.cancelledAt;
      final reason = rejected ? o.rejectReason : o.cancelReason;
      return _Section(
        title: rejected
            ? 'Order rejected'
            : o.cancelledBy == 'buyer'
                ? 'Cancelled by the buyer'
                : 'Order cancelled',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (when != null) Text(_dateTime.format(when), style: const TextStyle(color: _kSlate, fontSize: 12.5)),
            if (reason != null && reason.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Reason: $reason', style: const TextStyle(color: _kNavy, fontSize: 14)),
            ],
          ],
        ),
      );
    }
    final steps = [
      ('Placed', o.createdAt),
      ('Accepted', o.acceptedAt),
      ('Shipped', o.shippedAt),
      ('Delivered', o.deliveredAt),
    ];
    return _Section(
      title: 'Progress',
      child: Column(
        children: [
          for (var i = 0; i < steps.length; i++)
            _Step(
              label: steps[i].$1,
              time: steps[i].$2,
              done: steps[i].$2 != null,
              isLast: i == steps.length - 1,
            ),
        ],
      ),
    );
  }

  Widget _buildBuyer(SellerOrder o) {
    return _Section(
      title: 'Buyer',
      trailing: Text(o.isManual ? 'Manual entry' : 'Buyer app',
          style: const TextStyle(color: _kMuted, fontSize: 12, fontWeight: FontWeight.w600)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(o.buyerName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: _kNavy)),
          if (o.buyerCompany != null)
            Text(o.buyerCompany!, style: const TextStyle(color: _kSlate, fontSize: 13)),
          const SizedBox(height: 10),
          if (o.buyerPhone != null)
            _CopyRow(icon: Icons.phone_outlined, text: o.buyerPhone!, onCopied: () => _snack('Phone number copied')),
          if (o.buyerAddress != null)
            _CopyRow(icon: Icons.location_on_outlined, text: o.buyerAddress!, onCopied: () => _snack('Address copied')),
          if (!o.isManual) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton.icon(
                onPressed: () => openChatFromOrder(
                  context,
                  orderId: o.id,
                  order: ChatOrderCard(
                    id: o.id,
                    orderNumber: o.orderNumber,
                    status: o.status.api,
                    currency: o.currency,
                    total: o.total,
                  ),
                ),
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: const Text('Message buyer', style: TextStyle(fontWeight: FontWeight.w700)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _kNavy,
                  side: const BorderSide(color: Color(0xFFE2E8F0), width: 1.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
          if (o.buyerNote != null && o.buyerNote!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(8)),
              child: Text('Buyer note: ${o.buyerNote}', style: const TextStyle(color: Color(0xFF92400E), fontSize: 13)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildItems(SellerOrder o) {
    return _Section(
      title: 'Items (${o.items.length})',
      trailing: Text('${o.totalUnits} units', style: const TextStyle(color: _kMuted, fontSize: 12)),
      child: Column(
        children: [
          for (final item in o.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: item.imageUrl == null
                          ? const ColoredBox(color: Color(0xFFF1F5F9), child: Icon(Icons.inventory_2_outlined, color: _kMuted))
                          : Image.network(item.imageUrl!, fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFF1F5F9))),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.productName,
                            style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy, fontSize: 13.5)),
                        if (item.variantLabel != null)
                          Text(item.variantLabel!, style: const TextStyle(color: _kSlate, fontSize: 12.5)),
                        const SizedBox(height: 2),
                        Text(
                          '${item.quantity} ${item.shortUnit} × ${o.money(item.unitPrice)}',
                          style: const TextStyle(color: _kSlate, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  Text(o.money(item.lineTotal),
                      style: const TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 13.5)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPayment(SellerOrder o) {
    Widget row(String label, String value, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              Text(label, style: TextStyle(color: bold ? _kNavy : _kSlate, fontSize: bold ? 15 : 13.5,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
              const Spacer(),
              Text(value, style: TextStyle(color: color ?? _kNavy, fontSize: bold ? 16 : 13.5,
                  fontWeight: bold ? FontWeight.w900 : FontWeight.w600)),
            ],
          ),
        );
    return _Section(
      title: 'Payment',
      trailing: o.status.canEditMoney
          ? TextButton(onPressed: _busy ? null : () => _editMoney(o), child: const Text('Edit'))
          : null,
      child: Column(
        children: [
          row('Subtotal', o.money(o.subtotal)),
          row('Delivery charge', o.money(o.deliveryCharge)),
          if (o.discount > 0) row('Discount', '− ${o.money(o.discount)}', color: _kGreen),
          const Divider(height: 16),
          row('Total', o.money(o.total), bold: true),
          const SizedBox(height: 4),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('Payment is collected outside the app.', style: TextStyle(color: _kMuted, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildShipping(SellerOrder o) {
    final rows = <(String, String)>[
      if (o.shipBy != null) ('Ship by', _date.format(o.shipBy!) + (o.isOverdue ? '  (overdue)' : '')),
      if (o.courier != null) ('Courier', o.courier!),
      if (o.trackingNumber != null) ('Tracking no.', o.trackingNumber!),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return _Section(
      title: 'Shipping',
      child: Column(
        children: [
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  SizedBox(width: 110, child: Text(label, style: const TextStyle(color: _kSlate, fontSize: 13.5))),
                  Expanded(
                    child: SelectableText(
                      value,
                      style: TextStyle(
                        color: label == 'Ship by' && o.isOverdue ? _kDanger : _kNavy,
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildNotes(SellerOrder o) {
    final notes = o.sellerNotes;
    return _Section(
      title: 'Private notes',
      trailing: TextButton(
        onPressed: _busy ? null : () => _editNotes(o),
        child: Text(notes == null ? 'Add' : 'Edit'),
      ),
      child: Text(
        notes ?? 'Only you can see these. Add payment status, packing details, anything useful.',
        style: TextStyle(color: notes == null ? _kMuted : _kNavy, fontSize: 13.5, height: 1.45),
      ),
    );
  }

  Widget? _buildActionBar(SellerOrder o) {
    final actions = OrderActions(context);
    final (String, VoidCallback)? secondary = o.status.canCancel
        ? (o.status == OrderStatus.newOrder ? 'Reject' : 'Cancel order',
            () => _runAction(o.status == OrderStatus.newOrder ? actions.reject : actions.cancel))
        : null;
    final (String, VoidCallback)? primary = switch (o.status) {
      OrderStatus.newOrder => ('Accept order', () => _runAction(actions.accept)),
      OrderStatus.accepted => ('Mark as shipped', () => _runAction(actions.ship)),
      OrderStatus.shipped => ('Mark as delivered', () => _runAction(actions.deliver)),
      _ => null,
    };
    if (primary == null && secondary == null) return null;

    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: _kBorder)),
        ),
        child: _busy
            ? const SizedBox(
                height: 48,
                child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4))),
              )
            : Row(
                children: [
                  if (secondary != null)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: secondary.$2,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _kDanger,
                          side: const BorderSide(color: _kBorder),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(secondary.$1, style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  if (secondary != null && primary != null) const SizedBox(width: 12),
                  if (primary != null)
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: primary.$2,
                        style: FilledButton.styleFrom(
                          backgroundColor: _kYellow,
                          foregroundColor: _kNavy,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(primary.$1, style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Widget child;

  const _Section({required this.title, this.trailing, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 32,
            child: Row(
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: _kNavy)),
                const Spacer(),
                ?trailing,
              ],
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final String label;
  final DateTime? time;
  final bool done;
  final bool isLast;

  const _Step({required this.label, required this.time, required this.done, required this.isLast});

  @override
  Widget build(BuildContext context) {
    final color = done ? _kGreen : const Color(0xFFCBD5E1);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.only(top: 3),
                decoration: BoxDecoration(color: done ? color : Colors.white, shape: BoxShape.circle,
                    border: Border.all(color: color, width: 2)),
              ),
              if (!isLast) Expanded(child: Container(width: 2, color: color)),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
              child: Row(
                children: [
                  Text(label, style: TextStyle(fontWeight: FontWeight.w700, color: done ? _kNavy : _kMuted, fontSize: 13.5)),
                  const Spacer(),
                  if (time != null) Text(_dateTime.format(time!), style: const TextStyle(color: _kSlate, fontSize: 12)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CopyRow extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback onCopied;

  const _CopyRow({required this.icon, required this.text, required this.onCopied});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        Clipboard.setData(ClipboardData(text: text));
        onCopied();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: _kSlate),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(color: _kNavy, fontSize: 13.5, height: 1.35))),
            const Icon(Icons.copy_rounded, size: 15, color: _kMuted),
          ],
        ),
      ),
    );
  }
}
