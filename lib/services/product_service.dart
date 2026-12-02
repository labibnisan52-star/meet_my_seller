import 'package:meet_my_app_seller/core/api/api_client.dart';
import 'package:meet_my_app_seller/models/product_detail_model.dart';
import 'package:meet_my_app_seller/models/product_summary.dart';

class ProductService {
  ProductService({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  /// Largest page the backend returns.
  static const int _pageSize = 100;

  /// Creates a product owned by the signed-in seller. It is active (visible
  /// to buyers) immediately.
  Future<Map<String, dynamic>> createProduct(Map<String, dynamic> payload) async {
    final body = await _client.post('/products', payload);
    return body as Map<String, dynamic>;
  }

  /// Replaces a product's details, price tiers and variants in one go.
  Future<ProductDetailModel> updateProduct(String id, Map<String, dynamic> payload) async {
    final body = await _client.put('/products/$id', payload);
    return ProductDetailModel.fromJson(body as Map<String, dynamic>);
  }

  Future<void> setStatus(String id, {required bool active}) async {
    await _client.patch('/products/$id/status', {'status': active ? 'active' : 'inactive'});
  }

  Future<void> deleteProduct(String id) async {
    await _client.delete('/products/$id');
  }

  /// Quick edit of one variant's stock, price or default flag.
  Future<void> updateVariant(
    String productId,
    String variantId, {
    int? stock,
    double? price,
    bool? makeDefault,
  }) async {
    await _client.patch('/products/$productId/variants/$variantId', {
      'stock': ?stock,
      'price': ?price,
      if (makeDefault == true) 'is_default': true,
    });
  }

  /// All of the signed-in seller's products, newest first.
  Future<List<ProductSummary>> fetchAllMyProducts() async {
    final all = <ProductSummary>[];
    while (true) {
      final page = await _fetchList('/products/mine', _pageSize, all.length);
      all.addAll(page);
      if (page.length < _pageSize) return all;
    }
  }

  /// A store's active products, as buyers see them.
  Future<List<ProductSummary>> fetchStoreProducts(String sellerId) async {
    final all = <ProductSummary>[];
    while (true) {
      final body = await _client.get('/products', query: {
        'limit': '$_pageSize',
        'offset': '${all.length}',
        'seller_id': sellerId,
      });
      final page = (body as List)
          .map((e) => ProductSummary.fromJson(e as Map<String, dynamic>))
          .toList();
      all.addAll(page);
      if (page.length < _pageSize) return all;
    }
  }

  /// One page of the signed-in seller's products.
  Future<List<ProductSummary>> fetchMyProducts({int limit = 20, int offset = 0}) {
    return _fetchList('/products/mine', limit, offset);
  }

  /// Active products in the marketplace.
  Future<List<ProductSummary>> fetchProducts({int limit = 20, int offset = 0}) {
    return _fetchList('/products', limit, offset);
  }

  /// Other sellers' active products (Discover → Products).
  Future<List<ProductSummary>> fetchMarket({
    String? query,
    String? category,
    String? excludeSellerId,
    int limit = 20,
    int offset = 0,
  }) async {
    final q = query?.trim();
    final body = await _client.get('/products', query: {
      'limit': '$limit',
      'offset': '$offset',
      if (q != null && q.isNotEmpty) 'q': q,
      'category': ?category,
      'exclude_seller_id': ?excludeSellerId,
    });
    return (body as List).map((e) => ProductSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<ProductDetailModel> fetchProductDetail(String productId) async {
    final body = await _client.get('/products/$productId');
    return ProductDetailModel.fromJson(body as Map<String, dynamic>);
  }

  Future<List<ProductSummary>> _fetchList(String path, int limit, int offset) async {
    final body = await _client.get(path, query: {'limit': '$limit', 'offset': '$offset'});
    return (body as List)
        .map((e) => ProductSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
