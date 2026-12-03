import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/widgets/round_back_icon.dart';
import 'package:meet_my_app_seller/core/share_product.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:meet_my_app_seller/models/product_card_model.dart';
import 'package:meet_my_app_seller/models/product_detail_model.dart';
import 'package:meet_my_app_seller/screens/product_detail_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_add_product_screen.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/services/product_service.dart';
import 'package:provider/provider.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Theme Constants matching the design
// ─────────────────────────────────────────────────────────────────────────────
const _kHeaderYellow = Color(0xFFFADB2A);
const _kBg = Color(0xFFF6F7FA);
const _kCardBg = Colors.white;
const _kCardBorder = Color(0xFFEDF0F5);
const _kTextPrimary = Color(0xFF111827);
const _kTextSecondary = Color(0xFF64748B);
const _kTextMuted = Color(0xFF94A3B8);
const _kAmberAccent = Color(0xFFD97706);
const _kEmerald = Color(0xFF10B981);
const _kEmeraldDark = Color(0xFF047857);
const _kDanger = Color(0xFFEF4444);

class SellerProductDetailsScreen extends StatefulWidget {
  final String productId;
  final ProductDetailModel? initialProduct;

  const SellerProductDetailsScreen({
    super.key,
    required this.productId,
    this.initialProduct,
  });

  @override
  State<SellerProductDetailsScreen> createState() =>
      _SellerProductDetailsScreenState();
}

class _SellerProductDetailsScreenState
    extends State<SellerProductDetailsScreen> {
  final ProductService _productService = ProductService();
  late final PageController _pageController;

  ProductDetailModel? _product;
  bool _isLoading = true;
  String? _error;

  /// A save / status change / delete is in flight.
  bool _isBusy = false;

  int _selectedImageIndex = 0;
  final Map<String, String> _selectedVariationValues = {};
  bool _showAllVariants = false;
  bool _descriptionExpanded = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    if (widget.initialProduct != null) {
      _applyProduct(widget.initialProduct!);
      _isLoading = false;
    }
    _loadProduct();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _applyProduct(ProductDetailModel p) {
    _product = p;
    _selectedVariationValues.clear();
    if (p.variants.isNotEmpty) {
      final defaultVar = p.variants.firstWhere(
        (v) => v.isDefault,
        orElse: () => p.variants.first,
      );
      defaultVar.attributes.forEach((k, v) {
        _selectedVariationValues[k] = v;
      });
    }
  }

  Future<void> _loadProduct({bool silent = false}) async {
    if (!silent && _product == null) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final detail = await _productService.fetchProductDetail(widget.productId);
      if (!mounted) return;
      setState(() {
        _applyProduct(detail);
        _error = null;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (_product == null) {
          _error = e.toString().replaceFirst('Exception: ', '');
        }
        _isLoading = false;
      });
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Build
  // ───────────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: _buildAppBar(),
      body: _buildBody(),
      bottomNavigationBar: _product != null ? _buildBottomBar() : null,
    );
  }

  void _share(BuildContext btnContext, ProductDetailModel p) {
    final lo = p.minPrice, hi = p.maxPrice;
    final price = lo == null
        ? null
        : (hi == null || hi == lo)
            ? '${p.formatAmount(lo)} / ${p.shortUnit}'
            : '${p.formatAmount(lo)} – ${p.formatAmount(hi)} / ${p.shortUnit}';
    shareProduct(btnContext, productId: p.id, name: p.name, price: price, moq: '${p.moq} ${p.shortUnit}');
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: _kHeaderYellow,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      leading: IconButton(
        tooltip: 'Back',
        icon: const RoundBackIcon(),
        onPressed: () => Navigator.pop(context),
      ),
      titleSpacing: 4,
      title: Text(
        'Product Details',
        style: GoogleFonts.inter(
          color: _kTextPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      actions: [
        if (_product != null)
          Builder(
            builder: (btnContext) => IconButton(
              tooltip: 'Share product',
              icon: const Icon(Icons.share_outlined, color: _kTextPrimary, size: 22),
              onPressed: () => _share(btnContext, _product!),
            ),
          ),
        PopupMenuButton<String>(
          icon: const Icon(
            Icons.more_vert_rounded,
            color: _kTextPrimary,
            size: 22,
          ),
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          onSelected: (value) {
            if (value == 'toggle_status' && _product != null) {
              _toggleStatus(_product!);
            } else if (value == 'delete' && _product != null) {
              _deleteProduct(_product!);
            } else if (value == 'refresh') {
              _loadProduct();
            } else if (value == 'copy_id' && _product != null) {
              _copyProductId(_product!.shortDisplayId);
            } else if (value == 'preview' && _product != null) {
              _openPreviewAsBuyer(_product!);
            }
          },
          enabled: !_isBusy,
          itemBuilder: (_) => [
            if (_product != null)
              PopupMenuItem(
                value: 'toggle_status',
                child: Row(
                  children: [
                    Icon(
                      _product!.isActive
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                      color: _kTextPrimary,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _product!.isActive ? 'Make inactive' : 'Make active',
                      style: GoogleFonts.inter(fontSize: 14),
                    ),
                  ],
                ),
              ),
            PopupMenuItem(
              value: 'refresh',
              child: Row(
                children: [
                  const Icon(Icons.refresh_rounded, size: 18, color: _kTextPrimary),
                  const SizedBox(width: 10),
                  Text('Refresh', style: GoogleFonts.inter(fontSize: 14)),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'copy_id',
              child: Row(
                children: [
                  const Icon(Icons.copy_rounded, size: 18, color: _kTextPrimary),
                  const SizedBox(width: 10),
                  Text('Copy Product ID', style: GoogleFonts.inter(fontSize: 14)),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'preview',
              child: Row(
                children: [
                  const Icon(
                    Icons.visibility_outlined,
                    size: 18,
                    color: _kTextPrimary,
                  ),
                  const SizedBox(width: 10),
                  Text('Preview as buyer', style: GoogleFonts.inter(fontSize: 14)),
                ],
              ),
            ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'delete',
              child: Row(
                children: [
                  const Icon(Icons.delete_outline_rounded, size: 18, color: _kDanger),
                  const SizedBox(width: 10),
                  Text('Delete product', style: GoogleFonts.inter(fontSize: 14, color: _kDanger)),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBody() {
    if (_isLoading && _product == null) {
      return const Center(
        child: CircularProgressIndicator(color: _kHeaderYellow),
      );
    }

    if (_error != null && _product == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 48,
                color: _kDanger,
              ),
              const SizedBox(height: 12),
              Text(
                'Could not load product details',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: _kTextPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: _kTextSecondary,
                ),
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: _loadProduct,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kHeaderYellow,
                  foregroundColor: _kTextPrimary,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(
                  'Try Again',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final p = _product!;
    return RefreshIndicator(
      color: _kHeaderYellow,
      onRefresh: () => _loadProduct(silent: true),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildMediaCard(p),
            const SizedBox(height: 12),
            _buildTitleAndMetaCard(p),
            const SizedBox(height: 12),
            _buildQuickStatsRow(p),
            const SizedBox(height: 12),
            _buildWholesalePricingCard(p),
            if (p.variants.isNotEmpty) ...[
              const SizedBox(height: 12),
              _buildVariationsCard(p),
            ],
            const SizedBox(height: 12),
            _buildDescriptionCard(p),
            const SizedBox(height: 14),
            _buildPreviewAsBuyerButton(p),
          ],
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 1. Media / Gallery Card
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildMediaCard(ProductDetailModel p) {
    final images = p.imageUrls;
    final hasImages = images.isNotEmpty;
    final safeIndex = hasImages
        ? _selectedImageIndex.clamp(0, images.length - 1)
        : 0;
    final isPublished = p.isActive;

    return _SectionCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          // Main Hero Image
          AspectRatio(
            aspectRatio: 1.08,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasImages)
                    PageView.builder(
                      controller: _pageController,
                      itemCount: images.length,
                      onPageChanged: (idx) {
                        setState(() => _selectedImageIndex = idx);
                      },
                      itemBuilder: (context, idx) =>
                          _buildNetworkOrFileImage(images[idx]),
                    )
                  else
                    Container(
                      color: const Color(0xFFF1F5F9),
                      child: const Center(
                        child: Icon(
                          Icons.image_outlined,
                          size: 48,
                          color: _kTextMuted,
                        ),
                      ),
                    ),

                  // Top-left status badge (● ACTIVE / INACTIVE)
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isPublished
                            ? const Color(0xFFD1FAE5).withValues(alpha: 0.95)
                            : const Color(0xFFF1F5F9).withValues(alpha: 0.95),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: isPublished ? _kEmerald : _kTextSecondary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isPublished ? 'ACTIVE' : 'INACTIVE',
                            style: GoogleFonts.inter(
                              color: isPublished
                                  ? _kEmeraldDark
                                  : _kTextSecondary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Top-right COVER badge
                  if (safeIndex == 0 && hasImages)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _kHeaderYellow,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'COVER',
                          style: GoogleFonts.inter(
                            color: _kTextPrimary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),

                  // Bottom-right counter pill (1/5)
                  if (hasImages)
                    Positioned(
                      bottom: 12,
                      right: 12,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '${safeIndex + 1}/${images.length}',
                          style: GoogleFonts.inter(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),

          // Thumbnails + Manage button row
          SizedBox(
            height: 52,
            child: Row(
              children: [
                Expanded(
                  child: hasImages
                      ? ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: images.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, idx) {
                            final isSelected = idx == safeIndex;
                            return GestureDetector(
                              onTap: () {
                                setState(() => _selectedImageIndex = idx);
                                _pageController.animateToPage(
                                  idx,
                                  duration: const Duration(milliseconds: 250),
                                  curve: Curves.easeOut,
                                );
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: 52,
                                height: 52,
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: isSelected
                                        ? _kHeaderYellow
                                        : const Color(0xFFE2E8F0),
                                    width: isSelected ? 2 : 1,
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: _buildNetworkOrFileImage(images[idx]),
                                ),
                              ),
                            );
                          },
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => _showManagePhotosSheet(p),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.photo_library_outlined,
                          size: 15,
                          color: _kTextSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Manage',
                          style: GoogleFonts.inter(
                            color: _kTextPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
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

  // ───────────────────────────────────────────────────────────────────────────
  // 2. Title, Category, Keywords & Meta Card
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildTitleAndMetaCard(ProductDetailModel p) {
    final listedDate = p.createdAt != null
        ? DateFormat('d MMM yyyy').format(p.createdAt!.toLocal())
        : DateFormat('d MMM yyyy').format(DateTime.now());
    final shortId = p.shortDisplayId;

    return _SectionCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p.name,
            style: GoogleFonts.inter(
              color: _kTextPrimary,
              fontSize: 19,
              fontWeight: FontWeight.w800,
              height: 1.25,
              letterSpacing: -0.3,
            ),
          ),
          if ((p.category != null && p.category!.trim().isNotEmpty) ||
              p.keywords.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (p.category != null && p.category!.trim().isNotEmpty)
                  _buildTagChip(
                    label: p.category!.trim(),
                    bgColor: const Color(0xFFF1F5F9),
                    textColor: const Color(0xFF475569),
                  ),
                ...p.keywords.map(
                  (kw) => _buildTagChip(
                    label: kw,
                    bgColor: const Color(0xFFFEF3C7),
                    textColor: const Color(0xFFB45309),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                'Listed $listedDate',
                style: GoogleFonts.inter(
                  color: _kTextMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '•',
                  style: GoogleFonts.inter(
                    color: _kTextMuted,
                    fontSize: 12,
                  ),
                ),
              ),
              Text(
                'ID $shortId',
                style: GoogleFonts.inter(
                  color: _kTextSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 5),
              InkWell(
                onTap: () => _copyProductId(shortId),
                borderRadius: BorderRadius.circular(4),
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(
                    Icons.copy_rounded,
                    size: 13.5,
                    color: _kTextMuted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTagChip({
    required String label,
    required Color bgColor,
    required Color textColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          color: textColor,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 3. Quick Summary Stats Row (MOQ | Price range | Variants)
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildQuickStatsRow(ProductDetailModel p) {
    final minP = p.minPrice;
    final maxP = p.maxPrice;
    String priceRangeText;
    if (minP == null && maxP == null) {
      priceRangeText = '—';
    } else if (minP != null && maxP != null && (maxP - minP).abs() > 0.001) {
      priceRangeText = '${p.formatAmount(minP)} –\n${p.formatAmount(maxP)}';
    } else {
      priceRangeText = p.formatAmount(minP ?? maxP ?? 0);
    }

    final activeVariantsCount = p.variants.where((v) => v.isActive).length;
    final variantsLabel = p.variants.isEmpty
        ? 'Standard'
        : '$activeVariantsCount active';

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _buildSummaryStatBox(
              title: 'MOQ',
              value: '${p.moq} ${p.shortUnit}',
              valueColor: _kTextPrimary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _buildSummaryStatBox(
              title: 'Price range',
              value: priceRangeText,
              valueColor: _kTextPrimary,
              smallValueFont: priceRangeText.contains('\n'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _buildSummaryStatBox(
              title: 'Variants',
              value: variantsLabel,
              valueColor: _kEmerald,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryStatBox({
    required String title,
    required String value,
    required Color valueColor,
    bool smallValueFont = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      decoration: BoxDecoration(
        color: _kCardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kCardBorder),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              color: _kTextMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              color: valueColor,
              fontSize: smallValueFont ? 13.5 : 15,
              fontWeight: FontWeight.w800,
              height: 1.2,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 4. Wholesale Pricing Card
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildWholesalePricingCard(ProductDetailModel p) {
    final tiers = p.priceTiers;
    final basePrice = tiers.isNotEmpty ? tiers.first.price : 0.0;

    return _SectionCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeader(
            icon: Icons.sell_outlined,
            title: 'Wholesale Pricing',
          ),
          const SizedBox(height: 16),

          if (tiers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No bulk pricing tiers configured.',
                style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 13),
              ),
            )
          else ...[
            // Table Header
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(
                      'Quantity',
                      style: GoogleFonts.inter(
                        color: _kTextMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      'Price / unit',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        color: _kTextMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: Text(
                      'vs First Tier',
                      textAlign: TextAlign.right,
                      style: GoogleFonts.inter(
                        color: _kTextMuted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),

            // Tier Rows
            ...List.generate(tiers.length, (index) {
              final tier = tiers[index];
              final isFirst = index == 0;
              String comparisonText = 'Base price';
              bool isSavings = false;

              if (!isFirst && basePrice > 0) {
                final diff = basePrice - tier.price;
                if (diff > 0) {
                  final pct = ((diff / basePrice) * 100).round();
                  comparisonText = '-$pct% savings';
                  isSavings = true;
                } else if (diff < 0) {
                  final pct = (((-diff) / basePrice) * 100).round();
                  comparisonText = '+$pct%';
                }
              }

              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: Text(
                            tier.quantityLabel(p.shortUnit),
                            style: GoogleFonts.inter(
                              color: _kTextPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(
                            p.formatAmount(tier.price),
                            textAlign: TextAlign.center,
                            style: GoogleFonts.inter(
                              color: _kTextPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 4,
                          child: Text(
                            comparisonText,
                            textAlign: TextAlign.right,
                            style: GoogleFonts.inter(
                              color: isSavings ? _kEmerald : _kTextMuted,
                              fontSize: 12,
                              fontWeight: isSavings
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (index < tiers.length - 1)
                    const Divider(
                      height: 1,
                      thickness: 1,
                      color: Color(0xFFF1F5F9),
                    ),
                ],
              );
            }),
          ],

          // Sample Order Banner
          if (p.sampleEnabled && p.samplePrice != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFEDF2F7)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Sample order',
                    style: GoogleFonts.inter(
                      color: _kTextPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${p.formatAmount(p.samplePrice!)} / unit',
                    style: GoogleFonts.inter(
                      color: _kTextPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 5. Variations Card
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildVariationsCard(ProductDetailModel p) {
    final variants = p.variants;
    final varTypes = p.variationTypes.isNotEmpty
        ? p.variationTypes
        : (variants.isNotEmpty
            ? variants.first.attributes.keys.toList()
            : <String>[]);

    final totalCount = variants.length;
    final activeCount = variants.where((v) => v.isActive).length;
    final inactiveCount = totalCount - activeCount;

    final visibleVariants = (_showAllVariants || variants.length <= 5)
        ? variants
        : variants.take(5).toList();

    return _SectionCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(
            icon: Icons.layers_outlined,
            title: 'Variations ($totalCount SKUs)',
          ),
          const SizedBox(height: 16),

          // Attribute groups (e.g., Color (3) with image cards, Size (4) with pills)
          ...List.generate(varTypes.length, (typeIndex) {
            final typeName = varTypes[typeIndex];
            // Collect distinct options preserving order and associated image
            final optionImages = <String, String?>{};
            for (final v in variants) {
              final val = v.attributes[typeName];
              if (val != null && val.isNotEmpty) {
                optionImages.putIfAbsent(val, () => v.imageUrl);
                if (optionImages[val] == null &&
                    v.imageUrl != null &&
                    v.imageUrl!.isNotEmpty) {
                  optionImages[val] = v.imageUrl;
                }
              }
            }
            final options = optionImages.keys.toList();
            final selectedVal =
                _selectedVariationValues[typeName] ??
                (options.isNotEmpty ? options.first : null);
            final hasAnyImage =
                typeIndex == 0 &&
                optionImages.values.any((u) => u != null && u.isNotEmpty);

            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$typeName (${options.length})',
                    style: GoogleFonts.inter(
                      color: _kTextSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (hasAnyImage)
                    SizedBox(
                      height: 92,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: options.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, idx) {
                          final opt = options[idx];
                          final imgUrl = optionImages[opt];
                          final isSelected = opt == selectedVal;
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                _selectedVariationValues[typeName] = opt;
                              });
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: 90,
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? const Color(0xFFFFFBEB)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected
                                      ? _kHeaderYellow
                                      : const Color(0xFFE2E8F0),
                                  width: isSelected ? 1.6 : 1,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: SizedBox(
                                        width: double.infinity,
                                        child: imgUrl != null && imgUrl.isNotEmpty
                                            ? _buildNetworkOrFileImage(imgUrl)
                                            : Container(
                                                color: const Color(0xFFF1F5F9),
                                                child: const Icon(
                                                  Icons.image_outlined,
                                                  size: 20,
                                                  color: _kTextMuted,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    opt,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      color: isSelected
                                          ? _kTextPrimary
                                          : _kTextSecondary,
                                      fontSize: 11.5,
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: options.map((opt) {
                        final isSelected = opt == selectedVal;
                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              _selectedVariationValues[typeName] = opt;
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            constraints: const BoxConstraints(minWidth: 64),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFFEF9E7)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: isSelected
                                    ? _kTextPrimary
                                    : const Color(0xFFE2E8F0),
                                width: isSelected ? 1.4 : 1,
                              ),
                            ),
                            child: Text(
                              opt,
                              textAlign: TextAlign.center,
                              style: GoogleFonts.inter(
                                color: isSelected
                                    ? _kTextPrimary
                                    : _kTextSecondary,
                                fontSize: 12.5,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            );
          }),

          // Variants summary count line
          Text(
            'Variants ($totalCount) • $activeCount Active, $inactiveCount Inactive',
            style: GoogleFonts.inter(
              color: _kTextPrimary,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),

          // Variant SKU Rows
          ...List.generate(visibleVariants.length, (idx) {
            final v = visibleVariants[idx];
            return Padding(
              padding: EdgeInsets.only(
                bottom: idx == visibleVariants.length - 1 ? 0 : 8,
              ),
              child: _buildVariantRow(p, v, varTypes),
            );
          }),

          // Expand / Collapse all variants button
          if (variants.length > 5) ...[
            const SizedBox(height: 12),
            Center(
              child: InkWell(
                onTap: () {
                  setState(() => _showAllVariants = !_showAllVariants);
                },
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _showAllVariants
                            ? 'Show fewer variants'
                            : 'View all ${variants.length} variants',
                        style: GoogleFonts.inter(
                          color: _kAmberAccent,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _showAllVariants
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: _kAmberAccent,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVariantRow(
    ProductDetailModel p,
    ProductVariantModel v,
    List<String> varTypes,
  ) {
    // Stock isn't tracked any more; only older products may still have it.
    final isOut = v.stock != null && v.stock! <= 0;
    final isEnabled = v.isActive;
    final thumbUrl =
        (v.imageUrl != null && v.imageUrl!.isNotEmpty)
        ? v.imageUrl!
        : (p.imageUrls.isNotEmpty ? p.imageUrls.first : '');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: isEnabled ? const Color(0xFFF8FAFC) : const Color(0xFFFAFAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEDF2F7)),
      ),
      child: Row(
        children: [
          // Thumbnail
          ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: 44,
              height: 44,
              child: Opacity(
                opacity: isEnabled ? 1.0 : 0.45,
                child: thumbUrl.isNotEmpty
                    ? _buildNetworkOrFileImage(thumbUrl)
                    : Container(
                        color: const Color(0xFFE2E8F0),
                        child: const Icon(
                          Icons.image_outlined,
                          size: 20,
                          color: _kTextMuted,
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 10),

          // Title + Default badge + Price & Stock
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        v.labelForTypes(varTypes),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          color: isEnabled ? _kTextPrimary : _kTextMuted,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (v.isDefault) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: _kHeaderYellow,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              size: 10,
                              color: _kTextPrimary,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              'Default',
                              style: GoogleFonts.inter(
                                color: _kTextPrimary,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(
                      p.formatAmount(v.price),
                      style: GoogleFonts.inter(
                        color: isEnabled ? _kTextPrimary : _kTextMuted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        v.stock == null
                            ? 'per ${p.shortUnit}'
                            : isOut
                            ? 'Stock: 0 ${p.shortUnit} (Out of stock)'
                            : 'Stock: ${v.stock} ${p.shortUnit}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          color: isOut ? _kDanger : _kTextMuted,
                          fontSize: 11.5,
                          fontWeight: isOut ? FontWeight.w500 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Edit icon button
          IconButton(
            onPressed: () => _showEditVariantDialog(p, v, varTypes),
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.edit_outlined,
              size: 17,
              color: _kTextMuted,
            ),
          ),

          // Active toggle switch
          Transform.scale(
            scale: 0.78,
            child: Switch(
              value: v.isActive,
              activeThumbColor: Colors.white,
              activeTrackColor: _kEmerald,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: const Color(0xFFE2E8F0),
              trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
              onChanged: (val) {
                setState(() {
                  v.isActive = val;
                });
              },
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 6. Description Card
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildDescriptionCard(ProductDetailModel p) {
    final desc = (p.description != null && p.description!.trim().isNotEmpty)
        ? p.description!.trim()
        : 'No description provided for this product.';
    final isLong = desc.length > 180;

    return _SectionCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeader(
            icon: Icons.description_outlined,
            title: 'Description',
          ),
          const SizedBox(height: 12),
          Text(
            desc,
            maxLines: (_descriptionExpanded || !isLong) ? null : 4,
            overflow: (_descriptionExpanded || !isLong)
                ? TextOverflow.visible
                : TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              color: const Color(0xFF334155),
              fontSize: 13.5,
              height: 1.55,
              fontWeight: FontWeight.w400,
            ),
          ),
          if (isLong) ...[
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () {
                setState(() => _descriptionExpanded = !_descriptionExpanded);
              },
              child: Text(
                _descriptionExpanded ? 'Show less' : 'Read more',
                style: GoogleFonts.inter(
                  color: _kAmberAccent,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 7. Preview as buyer button
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildPreviewAsBuyerButton(ProductDetailModel p) {
    return OutlinedButton.icon(
      onPressed: () => _openPreviewAsBuyer(p),
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: _kTextPrimary,
        side: const BorderSide(color: Color(0xFF475569), width: 1.1),
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      icon: const Icon(Icons.visibility_outlined, size: 18),
      label: Text(
        'Preview as buyer',
        style: GoogleFonts.inter(
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // 8. Sticky Bottom Action Bar (Edit Product | Share)
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildBottomBar() {
    final p = _product!;
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        MediaQuery.of(context).padding.bottom + 12,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: _kCardBorder)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _isBusy
                  ? null
                  : () async {
                      final saved = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => SellerAddProductScreen(product: p),
                        ),
                      );
                      if (saved == true) _loadProduct(silent: true);
                    },
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: _kTextPrimary,
                side: const BorderSide(color: _kHeaderYellow, width: 1.6),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.edit_outlined, size: 17),
              label: Text(
                'Edit Product',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ElevatedButton.icon(
              onPressed: () => _shareProduct(p),
              style: ElevatedButton.styleFrom(
                backgroundColor: _kHeaderYellow,
                foregroundColor: _kTextPrimary,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.share_outlined, size: 17),
              label: Text(
                'Share',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Helper Actions & Dialogs
  // ───────────────────────────────────────────────────────────────────────────
  Widget _buildNetworkOrFileImage(String url) {
    const placeholder = ColoredBox(
      color: Color(0xFFF1F5F9),
      child: Center(
        child: Icon(Icons.image_outlined, size: 32, color: _kTextMuted),
      ),
    );
    if (url.isEmpty) return placeholder;
    if (kIsWeb || url.startsWith('http') || url.startsWith('blob:')) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder,
      );
    }
    return Image.file(
      File(url),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
    );
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _toggleStatus(ProductDetailModel p) async {
    final makeActive = !p.isActive;
    setState(() => _isBusy = true);
    try {
      await _productService.setStatus(p.id, active: makeActive);
      await _loadProduct(silent: true);
      if (mounted) {
        _showSnack(makeActive
            ? 'Product is now active and visible to buyers'
            : 'Product is now inactive and hidden from buyers');
      }
    } catch (e) {
      if (mounted) _showSnack('Could not update status: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _deleteProduct(ProductDetailModel p) async {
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

    setState(() => _isBusy = true);
    try {
      await _productService.deleteProduct(p.id);
      if (!mounted) return;
      _showSnack('"${p.name}" deleted');
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      _showSnack('Could not delete: $e');
    }
  }

  Future<void> _saveVariant(
    ProductDetailModel p,
    ProductVariantModel v, {
    double? price,
    int? stock,
    bool makeDefault = false,
  }) async {
    final id = v.id;
    if (id == null || (price == null && stock == null && !makeDefault)) return;
    setState(() => _isBusy = true);
    try {
      await _productService.updateVariant(p.id, id, price: price, stock: stock, makeDefault: makeDefault);
      await _loadProduct(silent: true);
      if (mounted) _showSnack('Variant updated');
    } catch (e) {
      if (mounted) _showSnack('Could not update variant: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _copyProductId(String shortId) {
    Clipboard.setData(ClipboardData(text: shortId));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied $shortId to clipboard'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _shareProduct(ProductDetailModel p) {
    final shareText =
        '${p.name} (${p.shortDisplayId}) - MOQ: ${p.moq} ${p.shortUnit}';
    Clipboard.setData(ClipboardData(text: shareText));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Product share info copied: ${p.name}'),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _openPreviewAsBuyer(ProductDetailModel p) {
    final minPrice = p.minPrice ?? 0.0;
    final maxPrice = p.maxPrice ?? minPrice;
    final cover = p.imageUrls.isNotEmpty ? p.imageUrls.first : '';

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ProductDetailScreen(
          product: ProductCardModel(
            company: context.read<AuthProvider>().seller?.displayName ?? '',
            name: p.name,
            currentPrice: minPrice,
            originalPrice: maxPrice,
            MOQ: p.moq.toDouble(),
            imageUrl: cover,
            discountPercent: 0,
            specs: {
              if (p.category != null) 'Category': p.category!,
              'MOQ': '${p.moq} ${p.shortUnit}',
              'Currency': p.currency,
            },
          ),
        ),
      ),
    );
  }

  void _showManagePhotosSheet(ProductDetailModel p) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Product Media (${p.imageUrls.length})',
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: _kTextPrimary,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (p.imageUrls.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        'No photos uploaded yet.',
                        style: GoogleFonts.inter(color: _kTextSecondary),
                      ),
                    ),
                  )
                else
                  SizedBox(
                    height: 100,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: p.imageUrls.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, idx) {
                        return GestureDetector(
                          onTap: () {
                            Navigator.pop(context);
                            setState(() => _selectedImageIndex = idx);
                            _pageController.jumpToPage(idx);
                          },
                          child: Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(
                                  width: 100,
                                  height: 100,
                                  child: _buildNetworkOrFileImage(
                                    p.imageUrls[idx],
                                  ),
                                ),
                              ),
                              if (idx == 0)
                                Positioned(
                                  top: 6,
                                  left: 6,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _kHeaderYellow,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'COVER',
                                      style: GoogleFonts.inter(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showEditVariantDialog(
    ProductDetailModel p,
    ProductVariantModel v,
    List<String> varTypes,
  ) {
    final priceCtrl = TextEditingController(
      text: v.price == v.price.roundToDouble()
          ? v.price.toInt().toString()
          : v.price.toString(),
    );
    bool isDefault = v.isDefault;
    String? dialogError;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                'Edit ${v.labelForTypes(varTypes)}',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: _kTextPrimary,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Price (${p.currencySymbol})',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      dialogError!,
                      style: GoogleFonts.inter(color: _kDanger, fontSize: 12.5),
                    ),
                  ],
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isDefault,
                    activeColor: _kHeaderYellow,
                    checkColor: _kTextPrimary,
                    title: Text(
                      'Set as default variant',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => isDefault = val);
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.inter(color: _kTextSecondary),
                  ),
                ),
                ElevatedButton(
                  onPressed: () {
                    final newPrice = double.tryParse(priceCtrl.text.trim());
                    if (newPrice == null || newPrice <= 0) {
                      setDialogState(() => dialogError = 'Enter a price above 0');
                      return;
                    }
                    Navigator.pop(context);
                    _saveVariant(
                      p,
                      v,
                      price: newPrice == v.price ? null : newPrice,
                      makeDefault: isDefault && !v.isDefault,
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kHeaderYellow,
                    foregroundColor: _kTextPrimary,
                    elevation: 0,
                  ),
                  child: Text(
                    'Save',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Reusable Section Card & Section Header with Gold Accent Bar
// ─────────────────────────────────────────────────────────────────────────────
class _SectionCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _SectionCard({
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: _kCardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _kCardBorder),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;

  const _SectionHeader({
    required this.icon,
    required this.title,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 3.5,
          height: 18,
          decoration: BoxDecoration(
            color: _kHeaderYellow,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Icon(
          icon,
          size: 18,
          color: _kAmberAccent,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.inter(
              color: _kTextPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
          ),
        ),
      ],
    );
  }
}
