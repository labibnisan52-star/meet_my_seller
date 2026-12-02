import 'dart:async';

import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/models/product_summary.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/providers/category_provider.dart';
import 'package:meet_my_app_seller/screens/seller/market_product_screen.dart';
import 'package:meet_my_app_seller/services/product_service.dart';
import 'package:provider/provider.dart';

const _kYellow = Color(0xFFFADB2A);
const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE5E7EB);

/// Discover → Products: other sellers' active products, with search and
/// category filters.
class MarketProductsView extends StatefulWidget {
  const MarketProductsView({super.key});

  @override
  State<MarketProductsView> createState() => _MarketProductsViewState();
}

class _MarketProductsViewState extends State<MarketProductsView> {
  static const _pageSize = 20;

  final _service = ProductService();
  final _searchCtrl = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;

  List<ProductSummary> _items = [];
  String? _category;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  int _request = 0;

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
    _debounce?.cancel();
    _searchCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  String? get _myId => context.read<AuthProvider>().seller?.id;

  Future<void> _reload() async {
    final id = ++_request;
    setState(() {
      _loading = _items.isEmpty;
      _error = null;
    });
    try {
      final page = await _service.fetchMarket(
        query: _searchCtrl.text,
        category: _category,
        excludeSellerId: _myId,
        limit: _pageSize,
      );
      if (!mounted || id != _request) return;
      setState(() {
        _items = page;
        _hasMore = page.length == _pageSize;
      });
    } catch (e) {
      if (mounted && id == _request) setState(() => _error = e.toString());
    } finally {
      if (mounted && id == _request) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    final id = _request;
    setState(() => _loadingMore = true);
    try {
      final page = await _service.fetchMarket(
        query: _searchCtrl.text,
        category: _category,
        excludeSellerId: _myId,
        limit: _pageSize,
        offset: _items.length,
      );
      if (!mounted || id != _request) return;
      final seen = _items.map((p) => p.id).toSet();
      setState(() {
        _items = [..._items, ...page.where((p) => !seen.contains(p.id))];
        _hasMore = page.length == _pageSize;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      setState(() => _items = []);
      _reload();
    });
  }

  void _setCategory(String? c) {
    if (c == _category) return;
    setState(() {
      _category = c;
      _items = [];
    });
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final categories = context.watch<CategoryProvider>().categories;
    return RefreshIndicator(
      color: _kNavy,
      onRefresh: _reload,
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _searchCtrl,
                onChanged: _onSearch,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search products from other sellers',
                  hintStyle: const TextStyle(color: Color(0xFFA8A29E)),
                  prefixIcon: const Icon(Icons.search, color: _kSlate),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: EdgeInsets.zero,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _kBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _kNavy),
                  ),
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                children: [
                  _Chip(label: 'All', selected: _category == null, onTap: () => _setCategory(null)),
                  for (final c in categories) ...[
                    const SizedBox(width: 8),
                    _Chip(label: c, selected: _category == c, onTap: () => _setCategory(c)),
                  ],
                ],
              ),
            ),
          ),
          if (_loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator(color: _kNavy)),
            )
          else if (_error != null && _items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text("Couldn't load products", style: TextStyle(fontWeight: FontWeight.w700)),
                    TextButton(onPressed: _reload, child: const Text('Try again')),
                  ],
                ),
              ),
            )
          else if (_items.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Center(
                  child: Text('No products found.', style: TextStyle(color: _kSlate)),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  mainAxisExtent: 150 + MediaQuery.textScalerOf(context).scale(110),
                ),
                delegate: SliverChildBuilderDelegate(
                  (_, i) => _ProductTile(product: _items[i]),
                  childCount: _items.length,
                ),
              ),
            ),
          if (_loadingMore)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(bottom: 24),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: _kNavy)),
              ),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Chip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: _kYellow,
        backgroundColor: Colors.white,
        side: BorderSide(color: selected ? _kYellow : _kBorder),
        labelStyle: TextStyle(color: _kNavy, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
      );
}

class _ProductTile extends StatelessWidget {
  final ProductSummary product;
  const _ProductTile({required this.product});

  @override
  Widget build(BuildContext context) {
    final p = product;
    final cover = p.imageUrls.isEmpty ? null : p.imageUrls.first;
    const placeholder = ColoredBox(color: Color(0xFFF5F5F4));
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => MarketProductScreen(productId: p.id, preview: p)),
        ),
        child: Ink(
          decoration: BoxDecoration(border: Border.all(color: _kBorder), borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 150,
                child: cover == null
                    ? placeholder
                    : Image.network(cover, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy, fontSize: 14)),
                      const SizedBox(height: 2),
                      Text(p.priceRangeText,
                          maxLines: 1,
                          style: const TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 15)),
                      Text('MOQ ${p.moq} ${p.shortUnit}', style: const TextStyle(color: _kSlate, fontSize: 12)),
                      const Spacer(),
                      Row(
                        children: [
                          Flexible(
                            child: Text(p.sellerName ?? 'Seller',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: _kSlate, fontSize: 12)),
                          ),
                          if (p.sellerVerified) ...[
                            const SizedBox(width: 3),
                            const Icon(Icons.verified, size: 13, color: Colors.blue),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
