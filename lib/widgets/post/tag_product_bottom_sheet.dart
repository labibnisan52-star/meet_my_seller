import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/models/product_summary.dart';
import 'package:meet_my_app_seller/services/product_service.dart';

const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kYellow = Color(0xFFF5BA00);

/// Lets the seller pick up to [max] of their own active products to tag.
/// Resolves to the new selection, or null if dismissed.
Future<List<ProductSummary>?> showTagProductsSheet(
  BuildContext context, {
  required List<ProductSummary> selected,
  int max = 5,
}) {
  return showModalBottomSheet<List<ProductSummary>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => _TagProductsSheet(initial: selected, max: max),
  );
}

class _TagProductsSheet extends StatefulWidget {
  final List<ProductSummary> initial;
  final int max;

  const _TagProductsSheet({required this.initial, required this.max});

  @override
  State<_TagProductsSheet> createState() => _TagProductsSheetState();
}

class _TagProductsSheetState extends State<_TagProductsSheet> {
  final ProductService _service = ProductService();
  late final List<ProductSummary> _selected = [...widget.initial];
  List<ProductSummary> _products = [];
  bool _loading = true;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final all = await _service.fetchAllMyProducts();
      if (mounted) setState(() => _products = all.where((p) => p.isActive).toList());
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _isSelected(ProductSummary p) => _selected.any((s) => s.id == p.id);

  void _toggle(ProductSummary p) {
    setState(() {
      if (_isSelected(p)) {
        _selected.removeWhere((s) => s.id == p.id);
      } else if (_selected.length < widget.max) {
        _selected.add(p);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final visible = q.isEmpty ? _products : _products.where((p) => p.name.toLowerCase().contains(q)).toList();

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Tag products  ${_selected.length}/${widget.max}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kNavy),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context, _selected),
                  child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFB8860B))),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search your products',
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
                filled: true,
                fillColor: const Color(0xFFF1F5F9),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(child: _buildList(visible)),
        ],
      ),
    );
  }

  Widget _buildList(List<ProductSummary> visible) {
    if (_loading) return const Center(child: CircularProgressIndicator(color: _kYellow));
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: _kSlate)),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ],
        ),
      );
    }
    if (_products.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'You have no active products to tag yet.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _kSlate),
          ),
        ),
      );
    }
    final full = _selected.length >= widget.max;
    return ListView.builder(
      itemCount: visible.length,
      itemBuilder: (_, i) {
        final p = visible[i];
        final selected = _isSelected(p);
        return CheckboxListTile(
          value: selected,
          onChanged: !selected && full ? null : (_) => _toggle(p),
          activeColor: _kYellow,
          checkColor: _kNavy,
          secondary: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 44,
              height: 44,
              child: p.coverUrl == null
                  ? const ColoredBox(color: Color(0xFFF1F5F9))
                  : Image.network(p.coverUrl!, fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFF1F5F9))),
            ),
          ),
          title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(p.priceRangeText),
        );
      },
    );
  }
}
