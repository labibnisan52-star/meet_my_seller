import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:meet_my_app_seller/models/incomplete_order.dart';
import 'package:meet_my_app_seller/models/post.dart' show timeAgo;

const _kInk = Color(0xFF1C1917);
const _kSub = Color(0xFF78716C);
const _kChipBorder = Color(0xFFE7E5E4);
const _kLeft = Color(0xFFB45309);

/// One incomplete order: who, what, how much, when, and how to reach them.
class IncompleteOrderCard extends StatelessWidget {
  final IncompleteOrder checkout;
  final VoidCallback? onTap;

  /// Null hides the Dismiss button.
  final VoidCallback? onDismiss;
  final bool busy;

  const IncompleteOrderCard({super.key, required this.checkout, this.onTap, this.onDismiss, this.busy = false});

  void _copy(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$label copied'), behavior: SnackBarBehavior.floating));
  }

  /// "45m ago", "3h ago", or "on 12 Nov" for older ones.
  static String _when(DateTime t) {
    final s = timeAgo(t);
    return RegExp(r'^\d+[mhd]$').hasMatch(s) ? '$s ago' : 'on $s';
  }

  @override
  Widget build(BuildContext context) {
    final c = checkout;
    final cover = c.items.isNotEmpty ? c.items.first.imageUrl : null;
    final contacts = <Widget>[
      if (c.buyerPhone != null)
        _ContactChip(label: c.buyerPhone!, onTap: () => _copy(context, 'Phone number', c.buyerPhone!)),
      if (c.buyerEmail != null)
        _ContactChip(label: c.buyerEmail!, onTap: () => _copy(context, 'Email', c.buyerEmail!)),
    ];
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Thumb(url: cover),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(c.buyerLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w700, color: _kInk, fontSize: 14)),
                            ),
                            if (c.isNew) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDC2626),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Text('New',
                                    style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(c.itemsSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _kSub, fontSize: 12.5)),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            const Icon(Icons.schedule_rounded, size: 13, color: _kLeft),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text('Left checkout ${_when(c.updatedAt)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: _kLeft, fontSize: 12, fontWeight: FontWeight.w500)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(c.value, style: const TextStyle(fontWeight: FontWeight.w800, color: _kInk, fontSize: 15)),
                ],
              ),
              if (contacts.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (var i = 0; i < contacts.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: contacts[i]),
                    ],
                  ],
                ),
              ],
              if (onDismiss != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: busy
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : TextButton(
                          onPressed: onDismiss,
                          style: TextButton.styleFrom(foregroundColor: _kSub, visualDensity: VisualDensity.compact),
                          child: const Text('Dismiss'),
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  final String? url;
  const _Thumb({this.url});

  @override
  Widget build(BuildContext context) {
    const placeholder = ColoredBox(color: Color(0xFFF5F5F4));
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 46,
        height: 46,
        child: url == null
            ? placeholder
            : Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder),
      ),
    );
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
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _kChipBorder),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _kInk, fontSize: 12.5, fontWeight: FontWeight.w500)),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.copy_rounded, size: 13, color: _kSub),
          ],
        ),
      ),
    );
  }
}
