import 'package:flutter/foundation.dart';
import 'package:meet_my_app_seller/core/api/api_client.dart';

/// Category and unit choices for the product form. They are managed in
/// Supabase (tables `categories` and `product_units`) and served by
/// GET /products/form-options. Until that loads (or if it fails) a built-in
/// list is used, so the form always works.
class CategoryProvider extends ChangeNotifier {
  CategoryProvider({ApiClient? client}) : _client = client ?? ApiClient();

  final ApiClient _client;

  static const _fallbackCategories = [
    "Women's Fashion",
    "Men's Fashion",
    'Footwear',
    'Bags & Luggage',
    'Jewelry',
    'Toys',
    'Footwear Accessories',
    'Fabrics & Garment Accessories',
    'Leather & Accessories',
    'Mobile Gadgets & Accessories',
    'Mobile Parts & Display',
    'Computer Parts & Accessories',
    'Electrical & Electronics',
    'Machinery & Parts',
    'Tools & Hardware',
    'Packaging & Printing',
    'Furniture',
    'Chemicals',
    'Motorcycle Parts & Accessories',
    'Car Parts & Accessories',
    'Agriculture & Food',
    'Health Accessories',
    'Sports Accessories',
    'Services',
  ];
  static const _fallbackUnits = [
    'Pieces [pcs]',
    'Kilograms [kg]',
    'Grams [g]',
    'Litres [L]',
    'Metres [m]',
    'Boxes [box]',
    'Dozens [doz]',
    'Sets [set]',
  ];

  List<String> _categories = _fallbackCategories;
  Map<String, String> _images = const {};
  List<String> _units = _fallbackUnits;
  bool _loaded = false;
  Future<void>? _inFlight;

  List<String> get categories => List.unmodifiable(_categories);
  List<String> get units => List.unmodifiable(_units);

  /// The category's picture (set by the admin), or null.
  String? imageFor(String category) => _images[category.trim().toLowerCase()];

  /// Loads once; later calls reuse the result. [force] reloads.
  Future<void> load({bool force = false}) {
    if (_loaded && !force) return Future.value();
    return _inFlight ??= _fetch().whenComplete(() => _inFlight = null);
  }

  Future<void> _fetch() async {
    try {
      final body = await _client.get('/products/form-options') as Map<String, dynamic>;
      List<String> names(dynamic v) =>
          ((v as List?) ?? const []).map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
      final cats = <String>[];
      final images = <String, String>{};
      for (final c in (body['categories'] as List?) ?? const []) {
        // Accepts {"name", "image_url"} or a plain name.
        final name = (c is Map ? c['name'] : c)?.toString().trim() ?? '';
        if (name.isEmpty) continue;
        cats.add(name);
        final url = c is Map ? c['image_url'] as String? : null;
        if (url != null && url.isNotEmpty) images[name.toLowerCase()] = url;
      }
      final units = names(body['units']);
      if (cats.isNotEmpty) {
        _categories = cats;
        _images = images;
      }
      if (units.isNotEmpty) _units = units;
      _loaded = true;
      notifyListeners();
    } catch (e) {
      debugPrint('Could not load product form options: $e');
    }
  }
}
