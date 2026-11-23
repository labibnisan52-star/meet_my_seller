import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:meet_my_app_seller/models/seller_order.dart';
import 'package:meet_my_app_seller/services/order_service.dart';

const _kNavy = Color(0xFF0F172A);
const _kDanger = Color(0xFFDC2626);
const _kYellow = Color(0xFFF5BA00);

/// Dialogs + API calls for order status changes. Each returns the updated
/// order, or null if the seller backed out or the request failed (an error
/// message is shown in that case).
class OrderActions {
  OrderActions(this.context, {OrderService? service}) : _service = service ?? OrderService();

  final BuildContext context;
  final OrderService _service;

  void _snack(String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<SellerOrder?> _run(Future<SellerOrder> Function() call, String done) async {
    try {
      final order = await call();
      _snack(done);
      return order;
    } catch (e) {
      _snack(e.toString());
      return null;
    }
  }

  Future<SellerOrder?> accept(SellerOrder order) async {
    DateTime? shipBy = order.shipBy;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Accept ${order.orderNumber}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Stock for these items will be reserved now.'),
              const SizedBox(height: 16),
              const Text('Ship by (optional)', style: TextStyle(fontWeight: FontWeight.w700, color: _kNavy)),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(shipBy == null ? 'Choose a date' : DateFormat('d MMM yyyy').format(shipBy!)),
                onPressed: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: shipBy ?? now,
                    firstDate: DateTime(now.year, now.month, now.day),
                    lastDate: now.add(const Duration(days: 365)),
                  );
                  if (picked != null) setLocal(() => shipBy = picked);
                },
              ),
              if (shipBy != null)
                TextButton(
                  onPressed: () => setLocal(() => shipBy = null),
                  child: const Text('Clear date'),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _kYellow, foregroundColor: _kNavy),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Accept order'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return null;
    return _run(() => _service.accept(order.id, shipBy: shipBy), '${order.orderNumber} accepted');
  }

  Future<SellerOrder?> reject(SellerOrder order) async {
    final reason = await _askReason(
      title: 'Reject ${order.orderNumber}?',
      hint: 'e.g. Out of stock, cannot deliver to this area',
      confirm: 'Reject order',
    );
    if (reason == null) return null;
    return _run(() => _service.reject(order.id, reason), '${order.orderNumber} rejected');
  }

  Future<SellerOrder?> cancel(SellerOrder order) async {
    final reason = await _askReason(
      title: 'Cancel ${order.orderNumber}?',
      message: order.status == OrderStatus.newOrder
          ? null
          : 'Reserved stock will be returned to your products.',
      hint: 'e.g. Buyer cancelled, payment not received',
      confirm: 'Cancel order',
    );
    if (reason == null) return null;
    return _run(() => _service.cancel(order.id, reason), '${order.orderNumber} cancelled');
  }

  Future<SellerOrder?> ship(SellerOrder order) async {
    final courier = TextEditingController(text: order.courier ?? '');
    final tracking = TextEditingController(text: order.trackingNumber ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Ship ${order.orderNumber}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: courier,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Courier (optional)', hintText: 'e.g. Sundarban, Pathao'),
            ),
            TextField(
              controller: tracking,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Tracking number (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _kYellow, foregroundColor: _kNavy),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Mark as shipped'),
          ),
        ],
      ),
    );
    final c = courier.text.trim();
    final t = tracking.text.trim();
    if (ok != true) return null;
    return _run(
      () => _service.ship(order.id, courier: c.isEmpty ? null : c, trackingNumber: t.isEmpty ? null : t),
      '${order.orderNumber} marked as shipped',
    );
  }

  Future<SellerOrder?> deliver(SellerOrder order) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Mark ${order.orderNumber} as delivered?'),
        content: const Text('Do this once the buyer has received the goods.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not yet')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _kYellow, foregroundColor: _kNavy),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Mark delivered'),
          ),
        ],
      ),
    );
    if (ok != true) return null;
    return _run(() => _service.markDelivered(order.id), '${order.orderNumber} delivered');
  }

  Future<String?> _askReason({
    required String title,
    String? message,
    required String hint,
    required String confirm,
  }) async {
    final ctrl = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (message != null) ...[Text(message), const SizedBox(height: 12)],
              TextField(
                controller: ctrl,
                autofocus: true,
                maxLength: 500,
                maxLines: 3,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: 'Reason', hintText: hint, errorText: error),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
            TextButton(
              onPressed: () {
                if (ctrl.text.trim().isEmpty) {
                  setLocal(() => error = 'Please give a reason');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(confirm, style: const TextStyle(color: _kDanger, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
    final reason = ctrl.text.trim();
    return ok == true ? reason : null;
  }
}
