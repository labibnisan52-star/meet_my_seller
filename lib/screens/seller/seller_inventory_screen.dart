import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/core/share_product.dart';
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

enum _SortOption { newest, oldest, nameAZ, priceLow, priceHigh }

const Map<_SortOption, String> _sortLabels = {
  _SortOption.newest: 'Newest',
  _SortOption.oldest: 'Oldest',
  _SortOption.nameAZ: 'Name (A–Z)',
  _SortOption.priceLow: 'Price: Low to High',
  _SortOption.priceHigh: 'Price: High to Low',
};

enum _CardAction { edit, share, toggleStatus, delete }

const _kBg = Color(0xFFF6F4EF);
const _kHeader = Color(0xFFFADB2A);
const _kNavy = Color(0xFF1C1917);
const _kMuted = Color(0xFFA8A29E);
const _kSlate = Color(0xFF78716C);
const _kBorder = Color(0xFFE7E5E4);
const _kDanger = Color(0xFFDC2626);
const _kGreen = Color(0xFF15803D);
const _kGreenDot = Color(0xFF3F8F4F);
const _kGoldDot = Color(0xFFC9A227);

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
        if (_selectedCategory != null &&
            !_categories.contains(_selectedCategory)) {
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
    return set.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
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
        sorted.sort(
          (a, b) => (b.createdAt ?? epoch).compareTo(a.createdAt ?? epoch),
        );
      case _SortOption.oldest:
        sorted.sort(
          (a, b) => (a.createdAt ?? epoch).compareTo(b.createdAt ?? epoch),
        );
      case _SortOption.nameAZ:
        sorted.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      case _SortOption.priceLow:
        sorted.sort(
          (a, b) => (a.priceMin ?? double.infinity).compareTo(
            b.priceMin ?? double.infinity,
          ),
        );
      case _SortOption.priceHigh:
        sorted.sort((a, b) => (b.priceMin ?? -1).compareTo(a.priceMin ?? -1));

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
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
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
      MaterialPageRoute(
        builder: (_) => SellerProductDetailsScreen(productId: p.id),
      ),
    );
    // The product may have been edited, (de)activated or deleted there.
    if (mounted) _fetchProducts(silent: true);
  }

  Future<void> _onCardAction(ProductSummary p, _CardAction action) async {
    switch (action) {
      case _CardAction.edit:
        await _editProduct(p);
      case _CardAction.share:
        await shareProduct(
          context,
          productId: p.id,
          name: p.name,
          price: '${p.priceRangeText} / ${p.shortUnit}',
          moq: '${p.moq} ${p.shortUnit}',
        );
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
        MaterialPageRoute(
          builder: (_) => SellerAddProductScreen(product: detail),
        ),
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
        _showSnack(
          makeActive
              ? '"${p.name}" is now active and visible to buyers'
              : '"${p.name}" is now inactive and hidden from buyers',
        );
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
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: _kDanger, fontWeight: FontWeight.w700),
            ),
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
        if (_selectedCategory != null &&
            !_categories.contains(_selectedCategory)) {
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
                color: _kNavy,
                onRefresh: () => _fetchProducts(silent: true),
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _PinnedHeaderDelegate(
                        height: _kFilterHeaderHeight,
                        background: _kBg,
                        child: _buildSearchAndFilters(),
                      ),
                    ),
                    if (!_isLoading && _error == null && visible.isNotEmpty)
                      SliverToBoxAdapter(
                        child: _buildResultsBar(visible.length),
                      ),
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

  /// Yellow header: title, Add product, and the Total / Active / Inactive card.
  Widget _buildTopBar() {
    final total = _products.length;
    final active = _products.where((p) => p.isActive).length;
    return Container(
      width: double.infinity,
      color: _kHeader,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 16,
        left: 16,
        right: 16,
        bottom: 16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'My products',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: _kNavy,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _addProduct,
                icon: const Icon(Icons.add, size: 20),
                label: Text(
                  'Add product',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    fontSize: 14.5,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: _kNavy,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _stat('Total', total, _kGoldDot, _StatusFilter.all),
                  ),
                  const VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: _kBorder,
                  ),
                  Expanded(
                    child: _stat(
                      'Active',
                      active,
                      _kGreenDot,
                      _StatusFilter.active,
                    ),
                  ),
                  const VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: _kBorder,
                  ),
                  Expanded(
                    child: _stat(
                      'Inactive',
                      total - active,
                      _kMuted,
                      _StatusFilter.inactive,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, int value, Color dot, _StatusFilter filter) {
    final selected = _statusFilter == filter && filter != _StatusFilter.all;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label products: $value. Show $label',
      child: InkWell(
        onTap: () => setState(() => _statusFilter = filter),
        child: Container(
          color: selected ? const Color(0xFFFDF6DC) : null,
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: dot,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      label,
                      style: GoogleFonts.inter(color: _kSlate, fontSize: 13.5),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '$value',
                  style: GoogleFonts.inter(
                    color: _kNavy,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Heights used by the pinned search/filter header (must add up exactly).
  static const double _kSearchHeight = 52;
  static const double _kFilterRowHeight = 44;
  static const double _kFilterHeaderHeight =
      16 + _kSearchHeight + 12 + _kFilterRowHeight + 8;

  Widget _buildSearchAndFilters() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 0, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: _buildSearchField(),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: _kFilterRowHeight,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(right: 16),
              children: [
                _buildStatusDropdown(),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: _kBorder,
                  ),
                ),
                _buildCategoryChip('All categories', null),
                for (final c in _categories) ...[
                  const SizedBox(width: 8),
                  _buildCategoryChip(c, c),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: _kBorder),
    );
    return SizedBox(
      height: _kSearchHeight,
      child: TextField(
        controller: _searchCtrl,
        onChanged: (v) => setState(() => _searchQuery = v),
        textInputAction: TextInputAction.search,
        style: GoogleFonts.inter(fontSize: 15, color: _kNavy),
        decoration: InputDecoration(
          hintText: 'Search by name or category',
          hintStyle: GoogleFonts.inter(fontSize: 15, color: _kMuted),
          prefixIcon: const Icon(Icons.search, color: _kSlate, size: 21),
          suffixIcon: _searchQuery.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close, size: 18, color: _kSlate),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _searchQuery = '');
                  },
                ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.zero,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: const BorderSide(color: _kNavy, width: 1.2),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusDropdown() {
    return Container(
      height: _kFilterRowHeight,
      padding: const EdgeInsets.only(left: 16, right: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _kBorder),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<_StatusFilter>(
          value: _statusFilter,
          isDense: true,
          borderRadius: BorderRadius.circular(12),
          dropdownColor: Colors.white,
          icon: const Padding(
            padding: EdgeInsets.only(left: 4),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 20,
              color: _kNavy,
            ),
          ),
          style: GoogleFonts.inter(
            fontSize: 14.5,
            fontWeight: FontWeight.w500,
            color: _kNavy,
          ),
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

  Widget _buildCategoryChip(String label, String? value) {
    final isSelected = _selectedCategory == value;
    return Semantics(
      button: true,
      selected: isSelected,
      child: GestureDetector(
        onTap: () => setState(() => _selectedCategory = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: isSelected ? _kHeader : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: isSelected ? _kHeader : _kBorder),
          ),
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 14.5,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: _kNavy,
            ),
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
          child: Center(
            child: CircularProgressIndicator(color: AppTheme.primaryGold),
          ),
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

    // Card = 150 px photo + text area. The text area grows with the phone's
    // text size so the MOQ / Stock row never gets cut off.
    final textArea = MediaQuery.textScalerOf(context).scale(150) + 30;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          mainAxisExtent: 150 + textArea,
        ),
        delegate: SliverChildBuilderDelegate((context, index) {
          final p = visible[index];
          return _ProductGridCard(
            product: p,
            busy: _busyIds.contains(p.id),
            onTap: () => _openDetails(p),
            onAction: (a) => _onCardAction(p, a),
          );
        }, childCount: visible.length),
      ),
    );
  }

  Widget _buildResultsBar(int shown) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                style: GoogleFonts.inter(fontSize: 14.5, color: _kSlate),
                children: [
                  const TextSpan(text: 'Showing '),
                  TextSpan(
                    text: '$shown',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: _kNavy,
                    ),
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
                              color: _kNavy,
                              decoration: TextDecoration.underline,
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
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            onSelected: (v) => setState(() => _sortOption = v),
            itemBuilder: (_) => [
              for (final o in _SortOption.values)
                PopupMenuItem(
                  value: o,
                  child: Text(
                    _sortLabels[o]!,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: o == _sortOption
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.sort_rounded, size: 20, color: _kNavy),
                  const SizedBox(width: 6),
                  Text(
                    _sortLabels[_sortOption]!,
                    style: GoogleFonts.inter(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: _kNavy,
                    ),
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

  _PinnedHeaderDelegate({
    required this.height,
    required this.background,
    required this.child,
  });

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(color: background, height: height, child: child);
  }

  @override
  bool shouldRebuild(covariant _PinnedHeaderDelegate oldDelegate) => true;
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
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _kBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 150,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: p.isActive ? 1 : 0.6,
                      child: _buildImage(),
                    ),
                    Positioned(
                      top: 10,
                      left: 10,
                      child: _StatusBadge(active: p.isActive),
                    ),
                    Positioned(top: 4, right: 4, child: _buildMenu()),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          color: _kNavy,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        p.category ?? 'Uncategorized',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(color: _kSlate, fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          p.priceRangeText,
                          maxLines: 1,
                          style: GoogleFonts.inter(
                            color: _kNavy,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      const Spacer(),
                      const Divider(height: 1, thickness: 1, color: _kBorder),
                      const SizedBox(height: 8),
                      if (p.totalStock == null)
                        _Meta(label: 'MOQ', value: '${p.moq} ${p.shortUnit}')
                      else
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: _Meta(label: 'MOQ', value: '${p.moq} ${p.shortUnit}')),
                              const VerticalDivider(width: 17, thickness: 1, color: _kBorder),
                              Expanded(child: _buildStock()),
                            ],
                          ),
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

  Widget _buildStock() {
    final stock = product.totalStock;
    if (stock == null) return const _Meta(label: 'Stock', value: '—');
    if (stock == 0) {
      return const _Meta(label: 'Stock', value: 'Out of stock', valueColor: _kDanger);
    }
    return _Meta(label: 'Stock', value: '$stock');
  }

  Widget _buildMenu() {
    if (busy) {
      return Container(
        width: 30,
        height: 30,
        margin: const EdgeInsets.all(6),
        padding: const EdgeInsets.all(7),
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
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
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.more_vert_rounded, size: 18, color: _kNavy),
      ),
      itemBuilder: (_) => [
        _menuItem(_CardAction.edit, Icons.edit_outlined, 'Edit'),
        _menuItem(_CardAction.share, Icons.share_outlined, 'Share'),
        _menuItem(
          _CardAction.toggleStatus,
          active ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          active ? 'Make inactive' : 'Make active',
        ),
        const PopupMenuDivider(),
        _menuItem(
          _CardAction.delete,
          Icons.delete_outline_rounded,
          'Delete',
          color: _kDanger,
        ),
      ],
    );
  }

  PopupMenuItem<_CardAction> _menuItem(
    _CardAction value,
    IconData icon,
    String label, {
    Color color = _kNavy,
  }) {
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 14,
              color: color,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImage() {
    const placeholder = ColoredBox(
      color: Color(0xFFF5F5F4),
      child: Center(
        child: Icon(Icons.image_outlined, size: 32, color: _kMuted),
      ),
    );
    final url = product.coverUrl;
    if (url == null || url.isEmpty) return placeholder;
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final bool active;

  const _StatusBadge({required this.active});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: active ? _kGreenDot : _kMuted,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            active ? 'Active' : 'Inactive',
            style: GoogleFonts.inter(
              color: active ? _kGreen : _kSlate,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _Meta({
    required this.label,
    required this.value,
    this.valueColor = _kNavy,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.inter(color: _kSlate, fontSize: 13)),
        const SizedBox(height: 1),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.inter(
            color: valueColor,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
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
            style: GoogleFonts.inter(
              color: _kNavy,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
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
            style: TextButton.styleFrom(foregroundColor: _kNavy),
            child: Text(
              actionLabel,
              style: GoogleFonts.inter(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
