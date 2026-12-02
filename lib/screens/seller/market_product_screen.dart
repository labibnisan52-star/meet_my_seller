import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/core/share_product.dart';
import 'package:meet_my_app_seller/models/product_detail_model.dart';
import 'package:meet_my_app_seller/models/product_summary.dart';
import 'package:meet_my_app_seller/screens/seller/chat/seller_chat_screen.dart';
import 'package:meet_my_app_seller/screens/seller/profile/seller_store_page.dart';
import 'package:meet_my_app_seller/services/product_service.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:provider/provider.dart';

const _kYellow = Color(0xFFFADB2A);
const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE5E7EB);
const _kSoft = Color(0xFFF4F2ED);

/// Another seller's product, read-only: photos, prices, minimum order,
/// description and the store, with Message / View store / Share.
class MarketProductScreen extends StatefulWidget {
  final String productId;

  /// List data shown while the full product loads.
  final ProductSummary? preview;

  const MarketProductScreen({super.key, required this.productId, this.preview});

  @override
  State<MarketProductScreen> createState() => _MarketProductScreenState();
}

class _MarketProductScreenState extends State<MarketProductScreen> {
  final _service = ProductService();
  ProductDetailModel? _product;
  String? _error;
  int _photo = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final p = await _service.fetchProductDetail(widget.productId);
      if (mounted) setState(() => _product = p);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  String? _priceText(ProductDetailModel p) {
    final lo = p.minPrice, hi = p.maxPrice;
    if (lo == null) return null;
    return hi == null || hi == lo ? p.formatAmount(lo) : '${p.formatAmount(lo)} – ${p.formatAmount(hi)}';
  }

  void _share(BuildContext btnContext) {
    final p = _product;
    if (p == null) return;
    final price = _priceText(p);
    shareProduct(
      btnContext,
      productId: p.id,
      name: p.name,
      price: price == null ? null : '$price / ${p.shortUnit}',
      moq: '${p.moq} ${p.shortUnit}',
    );
  }

  void _openStore(String sellerId) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => SellerStorePage(isPreview: true, sellerId: sellerId)),
      );

  @override
  Widget build(BuildContext context) {
    final p = _product;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: _kYellow,
        foregroundColor: _kNavy,
        surfaceTintColor: Colors.transparent,
        title: const Text('Product', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (p != null)
            Builder(
              builder: (btn) => IconButton(
                tooltip: 'Share product',
                icon: const Icon(Icons.share_outlined),
                onPressed: () => _share(btn),
              ),
            ),
        ],
      ),
      body: p == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator(color: _kNavy)
                  : Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: _kSlate)),
                          TextButton(onPressed: _load, child: const Text('Try again')),
                        ],
                      ),
                    ),
            )
          : _buildBody(p),
      bottomNavigationBar: p?.sellerId == null || p!.sellerId == context.read<AuthProvider>().seller?.id
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: _kBorder))),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _openStore(p.sellerId!),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _kNavy,
                          side: const BorderSide(color: _kBorder),
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('View store', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => openChatWithSeller(context, sellerId: p.sellerId!),
                        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                        label: const Text('Message seller', style: TextStyle(fontWeight: FontWeight.w800)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _kYellow,
                          foregroundColor: _kNavy,
                          elevation: 0,
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildBody(ProductDetailModel p) {
    final photos = p.imageUrls;
    final tiers = [...p.priceTiers]..sort((a, b) => a.minQty.compareTo(b.minQty));
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        AspectRatio(
          aspectRatio: 1.1,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Positioned.fill(
                child: photos.isEmpty
                    ? const ColoredBox(
                        color: _kSoft, child: Icon(Icons.image_outlined, size: 48, color: Color(0xFFA8A29E)))
                    : PageView.builder(
                        itemCount: photos.length,
                        onPageChanged: (i) => setState(() => _photo = i),
                        itemBuilder: (_, i) => Image.network(
                          photos[i],
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const ColoredBox(color: _kSoft),
                        ),
                      ),
              ),
              if (photos.length > 1)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.85), borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < photos.length; i++)
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 2.5),
                          width: i == _photo ? 16 : 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: i == _photo ? _kYellow : const Color(0xFFC9C4BA),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (p.category != null)
                Text(p.category!.toUpperCase(),
                    style: const TextStyle(
                        color: Color(0xFF8C6B16), fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
              const SizedBox(height: 4),
              Text(p.name, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: _kNavy)),
              const SizedBox(height: 14),
              if (tiers.isNotEmpty)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < tiers.length; i++)
                      Container(
                        width: 104,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: _kYellow, borderRadius: BorderRadius.circular(14)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(p.formatAmount(tiers[i].price),
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _kNavy)),
                            ),
                            Text(
                              i == tiers.length - 1 || tiers[i].maxQty == null
                                  ? '${tiers[i].minQty}+ ${p.shortUnit}'
                                  : '${tiers[i].minQty}–${tiers[i].maxQty} ${p.shortUnit}',
                              style: const TextStyle(fontSize: 12.5, color: Color(0xFF3D3420)),
                            ),
                          ],
                        ),
                      ),
                  ],
                )
              else if (_priceText(p) != null)
                Text('${_priceText(p)} / ${p.shortUnit}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _kNavy)),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(color: _kSoft, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    const Text('Minimum order', style: TextStyle(color: _kSlate)),
                    const Spacer(),
                    Text('${p.moq} ${p.shortUnit}', style: const TextStyle(fontWeight: FontWeight.w800, color: _kNavy)),
                  ],
                ),
              ),
              if (p.variants.isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text('Variations', style: TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 15)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final v in p.variants.where((v) => v.isActive))
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          border: Border.all(color: _kBorder),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(v.labelForTypes(p.variationTypes), style: const TextStyle(fontSize: 13)),
                      ),
                  ],
                ),
              ],
              if (p.description != null && p.description!.trim().isNotEmpty) ...[
                const SizedBox(height: 18),
                const Text('Description', style: TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 15)),
                const SizedBox(height: 6),
                Text(p.description!, style: const TextStyle(height: 1.5, color: Color(0xFF334155))),
              ],
              if (p.sellerId != null) ...[
                const SizedBox(height: 20),
                InkWell(
                  onTap: () => _openStore(p.sellerId!),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(border: Border.all(color: _kBorder), borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: _kYellow,
                          foregroundImage: p.sellerLogoUrl == null ? null : NetworkImage(p.sellerLogoUrl!),
                          child: Text(
                            (p.sellerName ?? '?').trim().isEmpty ? '?' : p.sellerName!.trim()[0].toUpperCase(),
                            style: const TextStyle(color: _kNavy, fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(p.sellerName ?? 'Seller',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy)),
                                  ),
                                  if (p.sellerVerified) ...[
                                    const SizedBox(width: 4),
                                    const Icon(Icons.verified, size: 16, color: Colors.blue),
                                  ],
                                ],
                              ),
                              const Text('View store', style: TextStyle(color: _kSlate, fontSize: 12.5)),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, color: _kSlate),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
