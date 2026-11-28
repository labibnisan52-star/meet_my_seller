import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:meet_my_app_seller/models/product_summary.dart';
import 'package:meet_my_app_seller/models/seller_model.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/screens/seller/edit_store_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_add_product_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_product_details_screen.dart';
import 'package:meet_my_app_seller/providers/post_feed_controller.dart';
import 'package:meet_my_app_seller/services/product_service.dart';
import 'package:meet_my_app_seller/services/seller_service.dart';
import 'package:meet_my_app_seller/widgets/post/create_post.dart';
import 'package:meet_my_app_seller/widgets/post/post_card.dart';
import 'package:provider/provider.dart';

const _kYellow = Color(0xFFFADB2A);
const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kMuted = Color(0xFF94A3B8);
const _kBorder = Color(0xFFE2E8F0);
const _kSoft = Color(0xFFF1F5F9);
const _kGreen = Color(0xFF10B981);

/// The seller's "Profile" tab: their store page with edit controls.
class SellerProfileTab extends StatelessWidget {
  const SellerProfileTab({super.key});

  @override
  Widget build(BuildContext context) => const SellerStorePage(isPreview: false);
}

/// Opens the store exactly as buyers will see it (no edit controls,
/// active products only).
Future<void> openStorePreview(BuildContext context) {
  return Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const SellerStorePage(isPreview: true)),
  );
}

enum _StoreTab { products, posts, reviews, about }

class SellerStorePage extends StatefulWidget {
  /// True for a read-only view: "View as Public", or another seller's store.
  final bool isPreview;

  /// Another seller's store (e.g. opened from a post); null for your own.
  final String? sellerId;

  const SellerStorePage({super.key, required this.isPreview, this.sellerId});

  @override
  State<SellerStorePage> createState() => _SellerStorePageState();
}

class _SellerStorePageState extends State<SellerStorePage> {
  final ProductService _productService = ProductService();
  final SellerService _sellerService = SellerService();
  final TextEditingController _searchCtrl = TextEditingController();
  late final PostFeedController _posts;

  /// Set when showing someone else's store.
  Seller? _otherSeller;
  bool _sellerLoading = false;
  String? _sellerError;

  List<ProductSummary> _products = [];
  bool _isLoading = true;
  String? _error;

  _StoreTab _tab = _StoreTab.products;
  String _query = '';
  String? _category;

  String? get _myId => context.read<AuthProvider>().seller?.id;

  /// Showing the signed-in seller's own store (editable or as preview).
  bool get _isOwnStore => widget.sellerId == null || widget.sellerId == _myId;

  /// Edit controls are shown.
  bool get _isOwner => !widget.isPreview && _isOwnStore;

  String get _storeId => (_isOwnStore ? _myId : widget.sellerId) ?? '';

  @override
  void initState() {
    super.initState();
    _posts = PostFeedController(sellerId: _storeId);
    if (!_isOwnStore) _fetchSeller();
    _fetchProducts();
    _posts.refresh();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _posts.dispose();
    super.dispose();
  }

  Future<void> _fetchSeller() async {
    setState(() {
      _sellerLoading = true;
      _sellerError = null;
    });
    try {
      final seller = await _sellerService.fetchSeller(widget.sellerId!);
      if (mounted) setState(() => _otherSeller = seller);
    } catch (e) {
      if (mounted) setState(() => _sellerError = e.toString());
    } finally {
      if (mounted) setState(() => _sellerLoading = false);
    }
  }

  Future<void> _fetchProducts({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final list = _isOwnStore
          ? await _productService.fetchAllMyProducts()
          : await _productService.fetchStoreProducts(_storeId);
      if (!mounted) return;
      setState(() {
        _products = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Buyers never see inactive products.
  List<ProductSummary> get _storeProducts =>
      _isOwner ? _products : _products.where((p) => p.isActive).toList();

  List<String> get _productCategories {
    final set = <String>{
      for (final p in _storeProducts)
        if (p.category != null && p.category!.trim().isNotEmpty) p.category!,
    };
    return set.toList()..sort();
  }

  List<ProductSummary> get _visibleProducts {
    final q = _query.trim().toLowerCase();
    return _storeProducts.where((p) {
      if (_category != null && p.category != _category) return false;
      if (q.isNotEmpty && !p.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  // ── Navigation ────────────────────────────────────────────────────────────

  void _openEditStore() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const EditStoreScreen()));
  }

  Future<void> _addProduct() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const SellerAddProductScreen()),
    );
    if (saved == true) _fetchProducts(silent: true);
  }

  Future<void> _openProduct(ProductSummary p) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SellerProductDetailsScreen(productId: p.id)),
    );
    if (mounted) _fetchProducts(silent: true);
  }

  void _showAccountSheet() {
    final auth = context.read<AuthProvider>();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: _Logo(seller: auth.seller, size: 40, radius: 10),
              title: Text(
                auth.seller?.displayName ?? '',
                style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy),
              ),
              subtitle: Text(auth.email ?? ''),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.storefront_outlined, color: _kNavy),
              title: const Text('Edit store profile'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _openEditStore();
              },
            ),
            ListTile(
              leading: const Icon(Icons.logout_rounded, color: Color(0xFFB91C1C)),
              title: const Text(
                'Log out',
                style: TextStyle(color: Color(0xFFB91C1C), fontWeight: FontWeight.w600),
              ),
              onTap: () async {
                Navigator.of(sheetContext).pop();
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Log out?'),
                    content: const Text('You will need to log in again to manage your store.'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        child: const Text('Log out', style: TextStyle(color: Color(0xFFB91C1C))),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) await auth.signOut();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final mine = context.watch<AuthProvider>().seller;
    final seller = _isOwnStore ? mine : _otherSeller;
    if (seller == null) {
      if (_isOwnStore) return const SizedBox.shrink();
      return Scaffold(
        appBar: AppBar(backgroundColor: _kYellow, foregroundColor: _kNavy),
        body: _sellerLoading
            ? const Center(child: CircularProgressIndicator(color: _kYellow))
            : _EmptyState(
                icon: Icons.storefront_outlined,
                title: "Couldn't load this store",
                message: _sellerError ?? 'Store not found.',
                actionLabel: 'Try again',
                onAction: _fetchSeller,
              ),
      );
    }

    final body = RefreshIndicator(
      color: _kYellow,
      onRefresh: () async {
        await Future.wait([
          _fetchProducts(silent: true),
          _posts.refresh(),
          _isOwnStore ? context.read<AuthProvider>().retryLoadProfile() : _fetchSeller(),
        ]);
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (_isOwner) _buildOwnerAppBar(),
          if (widget.isPreview && _isOwnStore) const SliverToBoxAdapter(child: _PreviewBanner()),
          if (_isOwner && !seller.profileComplete)
            SliverToBoxAdapter(child: _CompleteProfileCard(onTap: _openEditStore)),
          SliverToBoxAdapter(child: _buildHeader(seller)),
          SliverToBoxAdapter(child: _buildStats(seller)),
          SliverToBoxAdapter(child: _buildTabBar()),
          SliverToBoxAdapter(child: _buildTabContent(seller)),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );

    if (_isOwner) return ColoredBox(color: Colors.white, child: body);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: _kYellow,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _kNavy,
        title: Text(
          _isOwnStore ? 'Store preview' : seller.displayName,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: body,
    );
  }

  Widget _buildOwnerAppBar() {
    return SliverAppBar(
      backgroundColor: _kYellow,
      surfaceTintColor: Colors.transparent,
      pinned: true,
      elevation: 0,
      title: const Text(
        'My Profile',
        style: TextStyle(color: _kNavy, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -0.5),
      ),
      actions: [
        IconButton(
          tooltip: 'Account',
          icon: const Icon(Icons.settings, color: _kNavy, size: 26),
          onPressed: _showAccountSheet,
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _buildHeader(Seller seller) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            _Cover(url: seller.coverUrl, showHint: _isOwner, onTap: _isOwner ? _openEditStore : null),
            Positioned(
              bottom: -44,
              left: 16,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white, width: 4),
                  boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4, offset: Offset(0, 2))],
                ),
                child: _Logo(seller: seller, size: 88, radius: 14),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 120, right: 16, top: 12),
          child: SizedBox(
            height: 36,
            child: _isOwner
                ? Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => openStorePreview(context),
                          icon: const Icon(Icons.visibility_outlined, size: 16, color: _kNavy),
                          label: const Text('View as Public',
                              style: TextStyle(color: _kNavy, fontSize: 12, fontWeight: FontWeight.w600)),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: _kBorder),
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _openEditStore,
                          icon: const Icon(Icons.edit, size: 16, color: _kNavy),
                          label: const Text('Edit Store',
                              style: TextStyle(color: _kNavy, fontSize: 12, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _kYellow,
                            elevation: 0,
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  )
                : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      seller.displayName,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _kNavy, letterSpacing: -0.5),
                    ),
                  ),
                  if (seller.isVerified) ...[
                    const SizedBox(width: 6),
                    const Tooltip(
                      message: 'Verified by MeetMyProduct',
                      child: Icon(Icons.verified, color: Colors.blue, size: 20),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                [
                  seller.businessType ?? (_isOwner ? 'Business type not set' : null),
                  seller.address,
                ].whereType<String>().join('  ·  '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _kSlate, fontSize: 12.5, fontWeight: FontWeight.w500, height: 1.4),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (seller.isVerified)
                    const _Badge(
                      label: 'Verified',
                      fg: Color(0xFFFBBF24),
                      bg: _kNavy,
                    ),
                  if (seller.yearsInBusiness != null)
                    _Badge(
                      label: seller.yearsInBusiness! < 1
                          ? 'Est. ${seller.yearEstablished}'
                          : '${seller.yearsInBusiness} ${seller.yearsInBusiness == 1 ? 'yr' : 'yrs'} in business',
                      fg: const Color(0xFF92400E),
                      bg: const Color(0xFFFFFBEB),
                      border: const Color(0xFFFDE68A),
                    ),
                  for (final c in seller.mainCategories)
                    _Badge(label: c, fg: const Color(0xFF334155), bg: _kSoft),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStats(Seller seller) {
    final since = seller.createdAt == null ? '—' : DateFormat('MMM yyyy').format(seller.createdAt!.toLocal());
    final items = <Widget>[
      _Stat(value: _isLoading ? '…' : '${_storeProducts.length}', label: 'PRODUCTS'),
      _Stat(value: since, label: 'MEMBER SINCE'),
      if (_isOwner)
        _Stat(
          value: '${seller.profileCompleteness}%',
          label: 'PROFILE',
          valueColor: seller.profileCompleteness >= 100 ? const Color(0xFF059669) : const Color(0xFFD97706),
          onTap: seller.profileCompleteness >= 100 ? null : _openEditStore,
        ),
    ];
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kSoft),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 2))],
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const VerticalDivider(width: 1, color: _kSoft),
              Expanded(child: items[i]),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    String label(_StoreTab t) => switch (t) {
          _StoreTab.products => 'Products',
          _StoreTab.posts => 'Posts',
          _StoreTab.reviews => 'Reviews',
          _StoreTab.about => 'About',
        };
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _kSoft))),
      child: Row(
        children: [
          for (final t in _StoreTab.values)
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _tab = t),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: _tab == t ? _kYellow : Colors.transparent, width: 2.5),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    label(t),
                    style: TextStyle(
                      color: _tab == t ? _kNavy : _kSlate,
                      fontSize: 13,
                      fontWeight: _tab == t ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTabContent(Seller seller) {
    switch (_tab) {
      case _StoreTab.products:
        return _buildProductsTab();
      case _StoreTab.posts:
        return _buildPostsTab();
      case _StoreTab.reviews:
        return _EmptyState(
          icon: Icons.star_outline_rounded,
          title: 'No reviews yet',
          message: _isOwner
              ? 'Reviews from buyers who order from you will appear here.'
              : 'This store has no reviews yet.',
        );
      case _StoreTab.about:
        return _AboutTab(seller: seller, isOwner: _isOwner, onEdit: _openEditStore);
    }
  }

  Widget _buildPostsTab() {
    return ListenableBuilder(
      listenable: _posts,
      builder: (context, _) {
        final posts = _posts.posts;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Column(
            children: [
              if (_isOwner) ...[
                CreatePostCard(onPosted: _posts.prepend),
                const SizedBox(height: 14),
              ],
              if (_posts.isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator(color: _kYellow)),
                )
              else if (_posts.error != null && posts.isEmpty)
                _EmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: "Couldn't load posts",
                  message: _posts.error!,
                  actionLabel: 'Try again',
                  onAction: _posts.refresh,
                )
              else if (posts.isEmpty)
                _EmptyState(
                  icon: Icons.dynamic_feed_outlined,
                  title: 'No posts yet',
                  message: _isOwner
                      ? 'Your updates appear here and in the Discover feed.'
                      : 'This store has not posted any updates yet.',
                )
              else ...[
                for (final post in posts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: PostCard(post: post, controller: _posts, linkToStore: false),
                  ),
                if (_posts.hasMore)
                  TextButton(
                    onPressed: _posts.isLoadingMore ? null : _posts.loadMore,
                    child: Text(_posts.isLoadingMore ? 'Loading…' : 'Load more posts'),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildProductsTab() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator(color: _kYellow)),
      );
    }
    if (_error != null) {
      return _EmptyState(
        icon: Icons.cloud_off_rounded,
        title: "Couldn't load products",
        message: _error!,
        actionLabel: 'Try again',
        onAction: _fetchProducts,
      );
    }
    if (_storeProducts.isEmpty) {
      return _EmptyState(
        icon: Icons.inventory_2_outlined,
        title: 'No products yet',
        message: _isOwner
            ? 'Add products so buyers can find them on your store page.'
            : 'This store has no products listed yet.',
        actionLabel: _isOwner ? 'Add product' : null,
        onAction: _isOwner ? _addProduct : null,
      );
    }

    final visible = _visibleProducts;
    final categories = _productCategories;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    style: const TextStyle(fontSize: 13, color: _kNavy),
                    decoration: InputDecoration(
                      hintText: 'Search store products...',
                      hintStyle: const TextStyle(color: _kMuted, fontSize: 13),
                      prefixIcon: const Icon(Icons.search, size: 18, color: _kMuted),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close, size: 16, color: _kMuted),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                            ),
                      contentPadding: EdgeInsets.zero,
                      filled: true,
                      fillColor: Colors.white,
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: _kBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: _kYellow, width: 1.4),
                      ),
                    ),
                  ),
                ),
              ),
              if (_isOwner) ...[
                const SizedBox(width: 8),
                SizedBox(
                  height: 40,
                  child: ElevatedButton.icon(
                    onPressed: _addProduct,
                    icon: const Icon(Icons.add, size: 16, color: _kNavy),
                    label: const Text('Add', style: TextStyle(color: _kNavy, fontSize: 12.5, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kYellow,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (categories.length > 1)
          SizedBox(
            height: 32,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _FilterChip(
                  label: 'All (${_storeProducts.length})',
                  selected: _category == null,
                  onTap: () => setState(() => _category = null),
                ),
                for (final c in categories)
                  _FilterChip(
                    label: '$c (${_storeProducts.where((p) => p.category == c).length})',
                    selected: _category == c,
                    onTap: () => setState(() => _category = c),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Text('No products match your search.', style: TextStyle(color: _kSlate)),
          )
        else
          for (final p in visible)
            _StoreProductCard(
              product: p,
              showStatus: _isOwner,
              onTap: _isOwner ? () => _openProduct(p) : null,
            ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Pieces
// ─────────────────────────────────────────────────────────────────────────────

class _PreviewBanner extends StatelessWidget {
  const _PreviewBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: const Color(0xFFFEF9E3),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: const Text(
        'This is how buyers see your store. Inactive products are hidden.',
        style: TextStyle(color: Color(0xFF8C6B16), fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Shown on the Profile tab until the required business details are filled in.
class _CompleteProfileCard extends StatelessWidget {
  final VoidCallback onTap;

  const _CompleteProfileCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Material(
        color: const Color(0xFFFEF9E3),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFFADB2A)),
            ),
            child: const Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Complete your store profile',
                        style: TextStyle(color: Color(0xFF1B2A4A), fontSize: 14.5, fontWeight: FontWeight.w800),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Add your company name, contact and address so buyers can trust and reach you.',
                        style: TextStyle(color: Color(0xFF6B7280), fontSize: 12, height: 1.35),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: Color(0xFF8C6B16)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  final String? url;
  final bool showHint;
  final VoidCallback? onTap;

  const _Cover({required this.url, required this.showHint, this.onTap});

  @override
  Widget build(BuildContext context) {
    final hasImage = url != null && url!.isNotEmpty;
    return GestureDetector(
      onTap: hasImage ? null : onTap,
      child: Container(
        height: 160,
        width: double.infinity,
        color: const Color(0xFF1E293B),
        child: hasImage
            ? Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())
            : showHint
                ? const Center(
                    child: Text(
                      'Add a cover photo',
                      style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  )
                : null,
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  final Seller? seller;
  final double size;
  final double radius;

  const _Logo({required this.seller, required this.size, required this.radius});

  @override
  Widget build(BuildContext context) {
    final url = seller?.logoUrl;
    final initials = Center(
      child: Text(
        seller?.initials ?? '?',
        style: TextStyle(color: _kNavy, fontSize: size * 0.34, fontWeight: FontWeight.w800),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: size,
        height: size,
        color: _kYellow,
        child: url == null || url.isEmpty
            ? initials
            : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => initials),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color fg;
  final Color bg;
  final Color? border;

  const _Badge({required this.label, required this.fg, required this.bg, this.border});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: border == null ? null : Border.all(color: border!),
      ),
      child: Text(label, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  final Color valueColor;
  final VoidCallback? onTap;

  const _Stat({required this.value, required this.label, this.valueColor = _kNavy, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value,
                  style: TextStyle(color: valueColor, fontSize: 17, fontWeight: FontWeight.bold, height: 1.1)),
            ),
            const SizedBox(height: 3),
            Text(label,
                style: const TextStyle(color: _kMuted, fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: 0.5)),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? _kNavy : Colors.white,
            border: Border.all(color: selected ? _kNavy : _kBorder),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : const Color(0xFF475569),
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _StoreProductCard extends StatelessWidget {
  final ProductSummary product;
  final bool showStatus;
  final VoidCallback? onTap;

  const _StoreProductCard({required this.product, required this.showStatus, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = product;
    const placeholder = ColoredBox(
      color: _kSoft,
      child: Center(child: Icon(Icons.image_outlined, color: _kMuted)),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _kBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 80,
                    height: 80,
                    child: p.coverUrl == null
                        ? placeholder
                        : Image.network(p.coverUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => placeholder),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: _kNavy)),
                      const SizedBox(height: 2),
                      Text(p.category ?? 'Uncategorized', style: const TextStyle(color: _kMuted, fontSize: 11)),
                      const SizedBox(height: 8),
                      Text(p.priceRangeText,
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: _kNavy)),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text('MOQ ${p.moq} ${p.shortUnit}',
                              style: const TextStyle(color: _kSlate, fontSize: 11, fontWeight: FontWeight.w600)),
                          const Spacer(),
                          if (showStatus)
                            Text(
                              p.isActive ? 'Active' : 'Inactive',
                              style: TextStyle(
                                color: p.isActive ? _kGreen : _kMuted,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AboutTab extends StatelessWidget {
  final Seller seller;
  final bool isOwner;
  final VoidCallback onEdit;

  const _AboutTab({required this.seller, required this.isOwner, required this.onEdit});

  @override
  Widget build(BuildContext context) {
    final about = seller.about?.trim();
    final details = <(String, String)>[
      if (seller.businessType != null) ('Business type', seller.businessType!),
      if (seller.yearEstablished != null) ('Established', '${seller.yearEstablished}'),
      if (seller.mainCategories.isNotEmpty) ('Main categories', seller.mainCategories.join(', ')),
    ];
    final contact = <(IconData, String)>[
      if (seller.contactName != null) (Icons.person_outline_rounded, seller.contactName!),
      if (seller.phone != null) (Icons.phone_outlined, seller.phone!),
      if (seller.email.isNotEmpty) (Icons.mail_outline_rounded, seller.email),
      if (seller.address != null) (Icons.location_on_outlined, seller.address!),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading('About ${seller.displayName}'),
          const SizedBox(height: 8),
          if (about != null && about.isNotEmpty)
            Text(about, style: const TextStyle(fontSize: 14, color: Color(0xFF334155), height: 1.55))
          else
            Text(
              isOwner ? 'Tell buyers what you make or supply, and how you work.' : 'No description yet.',
              style: const TextStyle(fontSize: 13.5, color: _kMuted, height: 1.5),
            ),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 24),
            _heading('Company details'),
            const SizedBox(height: 10),
            for (final (label, value) in details)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 120,
                      child: Text(label, style: const TextStyle(color: _kSlate, fontSize: 13)),
                    ),
                    Expanded(
                      child: Text(value,
                          style: const TextStyle(color: _kNavy, fontSize: 13.5, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
          ],
          if (contact.isNotEmpty) ...[
            const SizedBox(height: 14),
            _heading('Contact'),
            const SizedBox(height: 10),
            for (final (icon, value) in contact)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, color: _kSlate, size: 18),
                    const SizedBox(width: 10),
                    Expanded(child: Text(value, style: const TextStyle(color: Color(0xFF334155), fontSize: 14))),
                  ],
                ),
              ),
          ],
          if (isOwner) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 16, color: _kNavy),
              label: const Text('Edit store details', style: TextStyle(color: _kNavy, fontWeight: FontWeight.w600)),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: _kBorder),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _heading(String text) =>
      Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: _kNavy));
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 40, 32, 20),
      child: Column(
        children: [
          Icon(icon, size: 44, color: _kMuted),
          const SizedBox(height: 12),
          Text(title,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(color: _kNavy, fontSize: 15.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(message,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(color: _kSlate, fontSize: 13, height: 1.4)),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: const Color(0xFFB8860B)),
              child: Text(actionLabel!, style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
            ),
          ],
        ],
      ),
    );
  }
}
