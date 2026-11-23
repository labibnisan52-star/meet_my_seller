import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meet_my_app_seller/models/incomplete_order.dart';
import 'package:meet_my_app_seller/models/post.dart' show timeAgo;

const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kMuted = Color(0xFF94A3B8);
const _kBorder = Color(0xFFE5E7EB);

/// One incomplete order: who, what, how much, when, and how to reach them.
class IncompleteOrderCard extends StatelessWidget {
  final IncompleteOrder checkout;

  /// Null hides the Dismiss button.
  final VoidCallback? onDismiss;
  final bool busy;

  const IncompleteOrderCard({super.key, required this.checkout, this.onDismiss, this.busy = false});

  void _copy(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$label copied'), behavior: SnackBarBehavior.floating));
  }

  @override
  Widget build(BuildContext context) {
    final c = checkout;
    final cover = c.items.isNotEmpty ? c.items.first.imageUrl : null;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: cover == null
                      ? const ColoredBox(
                          color: Color(0xFFF1F5F9), child: Icon(Icons.inventory_2_outlined, color: _kMuted, size: 20))
                      : Image.network(cover,
                          fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFF1F5F9))),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.buyerLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy, fontSize: 13.5)),
                    const SizedBox(height: 2),
                    Text(c.itemsSummary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _kSlate, fontSize: 12.5)),
                    const SizedBox(height: 2),
                    Text('Left checkout ${_when(c.updatedAt)}',
                        style: const TextStyle(color: _kMuted, fontSize: 11.5)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(c.value, style: const TextStyle(fontWeight: FontWeight.w900, color: _kNavy, fontSize: 14.5)),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (c.buyerPhone != null)
                _ContactChip(label: c.buyerPhone!, onTap: () => _copy(context, 'Phone number', c.buyerPhone!)),
              if (c.buyerEmail != null)
                _ContactChip(label: c.buyerEmail!, onTap: () => _copy(context, 'Email', c.buyerEmail!)),
              if (onDismiss != null)
                busy
                    ? const Padding(
                        padding: EdgeInsets.all(6),
                        child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : TextButton(
                        onPressed: onDismiss,
                        style: TextButton.styleFrom(
                          foregroundColor: _kSlate,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Dismiss'),
                      ),
            ],
          ),
        ],
      ),
    );
  }

  /// "45m ago", "3h ago", or "on 12 Nov" for older ones.
  static String _when(DateTime t) {
    final s = timeAgo(t);
    return RegExp(r'^\d+[mhd]$').hasMatch(s) ? '$s ago' : 'on $s';
  }
}

class _ContactChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _ContactChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _kBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _kNavy, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.copy_rounded, size: 13, color: _kMuted),
          ],
        ),
      ),
    );
  }
}
