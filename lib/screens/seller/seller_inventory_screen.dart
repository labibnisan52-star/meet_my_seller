import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:meet_my_app_seller/models/product_summary.dart';
import 'package:meet_my_app_seller/screens/seller/seller_add_product_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_product_details_screen.dart';
import 'package:meet_my_app_seller/services/product_service.dart';
import 'package:meet_my_app_seller/theme/app_theme.dart';

enum _StatusFilter { all, active, inactive }

const Map<_StatusFilter, String> _statusLabels = {
  _StatusFilter.all: 'All statuses',
  _StatusFilter.active: 'Active',
  _StatusFilter.inactive: 'Inactive',
};

enum _SortOption { newest, oldest, nameAZ, priceLow, priceHigh, stockLow }

const Map<_SortOption, String> _sortLabels = {
  _SortOption.newest: 'Newest',
  _SortOption.oldest: 'Oldest',
  _SortOption.nameAZ: 'Name (A–Z)',
  _SortOption.priceLow: 'Price: Low to High',
  _SortOption.priceHigh: 'Price: High to Low',
  _SortOption.stockLow: 'Stock: Low to High',
};

enum _CardAction { edit, toggleStatus, delete }

const _kBg = Color(0xFFF7F6F1);
const _kNavy = Color(0xFF0F172A);
const _kMuted = Color(0xFF94A3B8);
const _kSlate = Color(0xFF64748B);
const _kDanger = Color(0xFFDC2626);

/// Seller's "Products" tab: list, search, filter, sort, and manage products.
class SellerInventoryScreen extends StatefulWidget {
  const SellerInventoryScreen({super.key});

  @override
  State<SellerInventoryScreen> createState() => _SellerInventoryScreenState();
}

class _SellerInventoryScreenState extends State<SellerInventoryScreen> {
  final ProductService _productService = ProductService();
  final TextEditingController _searchCtrl = TextEditingController();

  List<ProductSummary> _products = [];
  bool _isLoading = true;
  String? _error;

  /// Products with an action in flight (their menu is disabled meanwhile).
  final Set<String> _busyIds = {};

  _StatusFilter _statusFilter = _StatusFilter.all;
  String? _selectedCategory;
  String _searchQuery = '';
  _SortOption _sortOption = _SortOption.newest;

  @override
  void initState() {
    super.initState();
    _fetchProducts();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  // ── Data ──────────────────────────────────────────────────────────────────

  Future<void> _fetchProducts({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final list = await _productService.fetchAllMyProducts();
      if (!mounted) return;
      setState(() {
        _products = list;
        _error = null;
        // Drop a category filter whose last product was deleted.
        if (_selectedCategory != null && !_categories.contains(_selectedCategory)) {
          _selectedCategory = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      if (silent && _products.isNotEmpty) {
        _showSnack('Could not refresh: $e');
      } else {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Categories that the seller's products actually use.
  List<String> get _categories {
    final set = <String>{
      for (final p in _products)
        if (p.category != null && p.category!.trim().isNotEmpty) p.category!,
    };
    return set.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  List<ProductSummary> get _visibleProducts {
    Iterable<ProductSummary> list = _products;
    switch (_statusFilter) {
      case _StatusFilter.active:
        list = list.where((p) => p.isActive);
      case _StatusFilter.inactive:
        list = list.where((p) => !p.isActive);
      case _StatusFilter.all:
        break;
    }
    if (_selectedCategory != null) {
      list = list.where((p) => p.category == _selectedCategory);
    }
    final q = _searchQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      list = list.where(
        (p) =>
            p.name.toLowerCase().contains(q) ||
            (p.category ?? '').toLowerCase().contains(q),
      );
    }

    final sorted = list.toList();
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    switch (_sortOption) {
      case _SortOption.newest:
        sorted.sort((a, b) => (b.createdAt ?? epoch).compareTo(a.createdAt ?? epoch));
      case _SortOption.oldest:
        sorted.sort((a, b) => (a.createdAt ?? epoch).compareTo(b.createdAt ?? epoch));
      case _SortOption.nameAZ:
        sorted.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case _SortOption.priceLow:
        sorted.sort((a, b) =>
            (a.priceMin ?? double.infinity).compareTo(b.priceMin ?? double.infinity));
      case _SortOption.priceHigh:
        sorted.sort((a, b) => (b.priceMin ?? -1).compareTo(a.priceMin ?? -1));
      case _SortOption.stockLow:
        // Unknown stock sorts last.
        sorted.sort((a, b) =>
            (a.totalStock ?? 1 << 30).compareTo(b.totalStock ?? 1 << 30));
    }
    return sorted;
  }

  bool get _hasFilters =>
      _statusFilter != _StatusFilter.all ||
      _selectedCategory != null ||
      _searchQuery.trim().isNotEmpty;

  void _clearFilters() {
    setState(() {
      _statusFilter = _StatusFilter.all;
      _selectedCategory = null;
      _searchQuery = '';
      _searchCtrl.clear();
    });
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _addProduct() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const SellerAddProductScreen()),
    );
    if (saved == true) _fetchProducts(silent: true);
  }

  Future<void> _openDetails(ProductSummary p) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SellerProductDetailsScreen(productId: p.id)),
    );
    // The product may have been edited, (de)activated or deleted there.
    if (mounted) _fetchProducts(silent: true);
  }

  Future<void> _onCardAction(ProductSummary p, _CardAction action) async {
    switch (action) {
      case _CardAction.edit:
        await _editProduct(p);
      case _CardAction.toggleStatus:
        await _toggleStatus(p);
      case _CardAction.delete:
        await _deleteProduct(p);
    }
  }

  Future<void> _editProduct(ProductSummary p) async {
    setState(() => _busyIds.add(p.id));
    try {
      final detail = await _productService.fetchProductDetail(p.id);
      if (!mounted) return;
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => SellerAddProductScreen(product: detail)),
      );
      if (saved == true) _fetchProducts(silent: true);
    } catch (e) {
      if (mounted) _showSnack('Could not open product: $e');
    } finally {
      if (mounted) setState(() => _busyIds.remove(p.id));
    }
  }

  Future<void> _toggleStatus(ProductSummary p) async {
    final makeActive = !p.isActive;
    void apply(String status) {
      final i = _products.indexWhere((x) => x.id == p.id);
      if (i != -1) _products[i] = _products[i].copyWith(status: status);
    }

    // Optimistic: flip now, revert if the server refuses.
    setState(() {
      _busyIds.add(p.id);
      apply(makeActive ? 'active' : 'inactive');
    });
    try {
      await _productService.setStatus(p.id, active: makeActive);
      if (mounted) {
        _showSnack(makeActive
            ? '"${p.name}" is now active and visible to buyers'
            : '"${p.name}" is now inactive and hidden from buyers');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => apply(p.status));
      _showSnack('Could not update status: $e');
    } finally {
      if (mounted) setState(() => _busyIds.remove(p.id));
    }
  }

  Future<void> _deleteProduct(ProductSummary p) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete product?'),
        content: Text(
          '"${p.name}" and all its variants, prices and photos will be permanently deleted. '
          'This cannot be undone.\n\nTo hide it from buyers instead, make it inactive.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: _kDanger, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyIds.add(p.id));
    try {
      await _productService.deleteProduct(p.id);
      if (!mounted) return;
      setState(() {
        _products.removeWhere((x) => x.id == p.id);
        if (_selectedCategory != null && !_categories.contains(_selectedCategory)) {
          _selectedCategory = null;
        }
      });
      _showSnack('"${p.name}" deleted');
    } catch (e) {
      if (mounted) _showSnack('Could not delete: $e');
    } finally {
      if (mounted) setState(() => _busyIds.remove(p.id));
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final visible = _visibleProducts;
    return Scaffold(
      backgroundColor: _kBg,
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildTopBar(),
            Expanded(
              child: RefreshIndicator(
                color: AppTheme.primaryGold,
                onRefresh: () => _fetchProducts(silent: true),
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 16)),
                    SliverToBoxAdapter(child: _buildStatsRow()),
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _PinnedHeaderDelegate(
                        height: _kFilterHeaderHeight,
                        background: _kBg,
                        child: _buildSearchAndFilters(),
                      ),
                    ),
                    if (!_isLoading && _error == null && visible.isNotEmpty)
                      SliverToBoxAdapter(child: _buildResultsBar(visible.length)),
                    _buildGrid(visible),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Container(
      width: double.infinity,
      color: const Color(0xFFFFC107),
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 14,
        left: 16,
        right: 16,
        bottom: 14,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'My Products',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                color: const Color(0xFF0B0F1A),
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: _addProduct,
            icon: const Icon(Icons.add, size: 20),
            label: Text('Add product', style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0B0F1A),
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsRow() {
    final total = _products.length;
    final active = _products.where((p) => p.isActive).length;

    Widget stat(String label, int value, Color dot, Color bg, Color border, _StatusFilter filter) {
      return Expanded(
        child: _StatCard(
          label: label,
          value: value,
          dotColor: dot,
          bgColor: bg,
          borderColor: _statusFilter == filter ? dot : border,
          onTap: () => setState(() => _statusFilter = filter),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            stat('TOTAL PRODUCTS', total, const Color(0xFFFFC107), const Color(0xFFFFFBE6),
                const Color(0xFFFDE68A), _StatusFilter.all),
            const SizedBox(width: 10),
            stat('ACTIVE PRODUCTS', active, const Color(0xFF10B981), const Color(0xFFEFFAF4),
                const Color(0xFFD1FAE5), _StatusFilter.active),
            const SizedBox(width: 10),
            stat('INACTIVE PRODUCTS', total - active, _kMuted, Colors.white,
                const Color(0xFFE2E8F0), _StatusFilter.inactive),
          ],
        ),
      ),
    );
  }

  // Heights used by the pinned search/filter header (must add up exactly).
  static const double _kSearchHeight = 46;
  static const double _kFilterRowHeight = 42;
  static const double _kCardPadding = 14;
  static const double _kFilterHeaderHeight =
      14 + 2 /* card border */ + _kCardPadding + _kSearchHeight + 12 + _kFilterRowHeight + _kCardPadding + 10;

  Widget _buildSearchAndFilters() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Container(
        padding: const EdgeInsets.all(_kCardPadding),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFEDEFF3)),
          boxShadow: [
            BoxShadow(
              color: _kNavy.withValues(alpha: 0.03),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildSearchField(),
            const SizedBox(height: 12),
            SizedBox(
              height: _kFilterRowHeight,
              child: Row(
                children: [
                  _buildStatusDropdown(),
                  const SizedBox(width: 10),
                  Expanded(child: _buildCategoryTabs()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchField() {
    return SizedBox(
      height: _kSearchHeight,
      child: TextField(
        controller: _searchCtrl,
        onChanged: (v) => setState(() => _searchQuery = v),
        textInputAction: TextInputAction.search,
        style: GoogleFonts.inter(fontSize: 14, color: _kNavy),
        decoration: InputDecoration(
          hintText: 'Search by name or category...',
          hintStyle: GoogleFonts.inter(fontSize: 14, color: _kMuted),
          prefixIcon: const Icon(Icons.search, color: _kMuted, size: 20),
          suffixIcon: _searchQuery.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close, size: 18, color: _kMuted),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
                ),
          filled: true,
          fillColor: const Color(0xFFF7F9FC),
          contentPadding: EdgeInsets.zero,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFE5E9F0)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Color(0xFFFFC107), width: 1.5),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusDropdown() {
    return Container(
      height: _kFilterRowHeight,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E9F0)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<_StatusFilter>(
          value: _statusFilter,
          isDense: true,
          borderRadius: BorderRadius.circular(12),
          dropdownColor: Colors.white,
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: Color(0xFF475569)),
          style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: const Color(0xFF1E293B)),
          onChanged: (v) {
            if (v != null) setState(() => _statusFilter = v);
          },
          items: [
            for (final f in _StatusFilter.values)
              DropdownMenuItem(value: f, child: Text(_statusLabels[f]!)),
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryTabs() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F4F8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _buildCategoryTab('All categories', null),
          for (final c in _categories) _buildCategoryTab(c, c),
        ],
      ),
    );
  }

  Widget _buildCategoryTab(String label, String? value) {
    final isSelected = _selectedCategory == value;
    return GestureDetector(
      onTap: () => setState(() => _selectedCategory = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFFFC107) : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: isSelected ? const Color(0xFF0B0F1A) : _kSlate,
          ),
        ),
      ),
    );
  }

  Widget _buildGrid(List<ProductSummary> visible) {
    if (_isLoading) {
      return const SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(child: CircularProgressIndicator(color: AppTheme.primaryGold)),
        ),
      );
    }
    if (_error != null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: _EmptyState(
          icon: Icons.cloud_off_rounded,
          title: "Couldn't load your products",
          message: _error!,
          actionLabel: 'Try again',
          onAction: _fetchProducts,
        ),
      );
    }
    if (_products.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: _EmptyState(
          icon: Icons.inventory_2_outlined,
          title: 'No products yet',
          message: 'Add your first product so buyers can find and order it.',
          actionLabel: 'Add product',
          onAction: _addProduct,
        ),
      );
    }
    if (visible.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: _EmptyState(
          icon: Icons.search_off_rounded,
          title: 'No matching products',
          message: 'Try a different search or filter.',
          actionLabel: 'Clear filters',
          onAction: _clearFilters,
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 14,
          mainAxisExtent: 318,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final p = visible[index];
            return _ProductGridCard(
              product: p,
              busy: _busyIds.contains(p.id),
              onTap: () => _openDetails(p),
              onAction: (a) => _onCardAction(p, a),
            );
          },
          childCount: visible.length,
        ),
      ),
    );
  }

  Widget _buildResultsBar(int shown) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w500, color: _kSlate),
                children: [
                  const TextSpan(text: 'Showing '),
                  TextSpan(
                    text: '$shown',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: _kNavy),
                  ),
                  TextSpan(text: ' of ${_products.length}'),
                  if (_hasFilters)
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: GestureDetector(
                        onTap: _clearFilters,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            'Clear',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFB8860B),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          PopupMenuButton<_SortOption>(
            initialValue: _sortOption,
            tooltip: 'Sort products',
            color: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            onSelected: (v) => setState(() => _sortOption = v),
            itemBuilder: (_) => [
              for (final o in _SortOption.values)
                PopupMenuItem(
                  value: o,
                  child: Text(
                    _sortLabels[o]!,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: o == _sortOption ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.sort_rounded, size: 18, color: Color(0xFF334155)),
                  const SizedBox(width: 4),
                  Text(
                    _sortLabels[_sortOption]!,
                    style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w600, color: const Color(0xFF334155)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pinned header delegate (keeps search / status / categories visible)
// ─────────────────────────────────────────────────────────────────────────────
class _PinnedHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double height;
  final Color background;
  final Widget child;

  _PinnedHeaderDelegate({required this.height, required this.background, required this.child});

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(color: background, height: height, child: child);
  }

  @override
  bool shouldRebuild(covariant _PinnedHeaderDelegate oldDelegate) => true;
}

// ─────────────────────────────────────────────────────────────────────────────
// Stat card (Total / Active / Inactive) — tap to filter
// ─────────────────────────────────────────────────────────────────────────────
class _StatCard extends StatelessWidget {
  final String label;
  final int value;
  final Color dotColor;
  final Color bgColor;
  final Color borderColor;
  final VoidCallback onTap;

  const _StatCard({
    required this.label,
    required this.value,
    required this.dotColor,
    required this.bgColor,
    required this.borderColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label,
                      style: GoogleFonts.inter(
                        color: _kSlate,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '$value',
                style: GoogleFonts.inter(
                  color: const Color(0xFF0B0F1A),
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Product card
// ─────────────────────────────────────────────────────────────────────────────
class _ProductGridCard extends StatelessWidget {
  final ProductSummary product;
  final bool busy;
  final VoidCallback onTap;
  final ValueChanged<_CardAction> onAction;

  const _ProductGridCard({
    required this.product,
    required this.busy,
    required this.onTap,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final p = product;
    return Opacity(
      opacity: p.isActive ? 1 : 0.78,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFEDEFF3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 150,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildImage(),
                      Positioned(top: 10, left: 10, child: _StatusBadge(active: p.isActive)),
                      Positioned(top: 4, right: 4, child: _buildMenu()),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: _kNavy,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            height: 1.22,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          p.category ?? 'Uncategorized',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(color: _kMuted, fontSize: 11.5, fontWeight: FontWeight.w500),
                        ),
                        const Spacer(),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            p.priceRangeText,
                            maxLines: 1,
                            style: GoogleFonts.inter(
                              color: _kNavy,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: _MetaChip(label: 'MOQ', value: '${p.moq} ${p.shortUnit}')),
                            const SizedBox(width: 6),
                            Expanded(child: _buildStockChip()),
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
      ),
    );
  }

  Widget _buildStockChip() {
    final stock = product.totalStock;
    if (stock == null) return const _MetaChip(label: 'Stock', value: '—');
    if (stock == 0) {
      return const _MetaChip(label: 'Stock', value: 'Out', valueColor: _kDanger, bg: Color(0xFFFEF2F2));
    }
    return _MetaChip(label: 'Stock', value: '$stock');
  }

  Widget _buildMenu() {
    if (busy) {
      return Container(
        width: 36,
        height: 36,
        padding: const EdgeInsets.all(9),
        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        child: const CircularProgressIndicator(strokeWidth: 2, color: _kNavy),
      );
    }
    final active = product.isActive;
    return PopupMenuButton<_CardAction>(
      tooltip: 'Product actions',
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: onAction,
      icon: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: _kNavy.withValues(alpha: 0.12), blurRadius: 6)],
        ),
        child: const Icon(Icons.more_vert_rounded, size: 18, color: _kNavy),
      ),
      itemBuilder: (_) => [
        _menuItem(_CardAction.edit, Icons.edit_outlined, 'Edit'),
        _menuItem(
          _CardAction.toggleStatus,
          active ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          active ? 'Make inactive' : 'Make active',
        ),
        const PopupMenuDivider(),
        _menuItem(_CardAction.delete, Icons.delete_outline_rounded, 'Delete', color: _kDanger),
      ],
    );
  }

  PopupMenuItem<_CardAction> _menuItem(_CardAction value, IconData icon, String label, {Color color = _kNavy}) {
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Text(label, style: GoogleFonts.inter(fontSize: 14, color: color, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _buildImage() {
    const placeholder = ColoredBox(
      color: Color(0xFFF1F5F9),
      child: Center(child: Icon(Icons.image_outlined, size: 36, color: _kMuted)),
    );
    final url = product.coverUrl;
    if (url == null || url.isEmpty) return placeholder;
    return Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder);
  }
}

class _StatusBadge extends StatelessWidget {
  final bool active;

  const _StatusBadge({required this.active});

  @override
  Widget build(BuildContext context) {
    final fg = active ? const Color(0xFF047857) : const Color(0xFF475569);
    final bg = active ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9);
    final border = active ? const Color(0xFFA7F3D0) : const Color(0xFFCBD5E1);
    final dot = active ? const Color(0xFF10B981) : _kMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(
            active ? 'Active' : 'Inactive',
            style: GoogleFonts.inter(color: fg, fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  final Color bg;

  const _MetaChip({
    required this.label,
    required this.value,
    this.valueColor = _kNavy,
    this.bg = const Color(0xFFF7F9FC),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: GoogleFonts.inter(color: _kMuted, fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 0.6),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(color: valueColor, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 100),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: _kMuted),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(color: _kNavy, fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(color: _kSlate, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFB8860B)),
            child: Text(actionLabel, style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
