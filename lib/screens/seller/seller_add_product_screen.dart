import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:meet_my_app_seller/models/product_detail_model.dart';
import 'package:provider/provider.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/providers/category_provider.dart';
import 'package:meet_my_app_seller/services/upload_service.dart';
import 'package:meet_my_app_seller/services/product_service.dart';

const _kGold = Color(0xFFFADB2A);
const _kGoldDeep = Color(0xFFB45309);
const _kGoldSoft = Color(0xFFFEF6CA);
const _kBg = Color(0xFFF6F4EF);
const _kCardBg = Colors.white;
const _kBorder = Color(0xFFE7E5E4);
const _kTile = Color(0xFFF4F2ED);
const _kField = Color(0xFFF9F8F6);
const _kTextPrimary = Color(0xFF1C1917);
const _kTextSecondary = Color(0xFF78716C);
const _kTextMuted = Color(0xFFA8A29E);
const _kDanger = Color(0xFFDC2626);

/// Most photos a product can have.
const _kMaxPhotos = 8;

/// Saved product images are URLs; newly picked ones are local file paths.
bool _isRemote(dynamic path) => path is String && path.startsWith('http');

// Ready-made sizes the seller can tap to add.
const List<String> _kLetterSizes = ['XS', 'S', 'M', 'L', 'XL', 'XXL', '3XL', '4XL'];
const List<String> _kNumberSizes = ['28', '30', '32', '34', '36', '38', '40', '42', '44'];
const int _kMaxSizes = 15;

// Helper data classes for variations
class ImageOption {
  final int id; // unique, stable even if renamed
  final TextEditingController nameCtrl;
  String? localPath; // preview (blob url on web)
  String? uploadedUrl; // server url from UploadService
  bool uploading;

  ImageOption({required this.id, required this.nameCtrl, this.localPath, this.uploadedUrl, this.uploading = false});
}

class VariationCombo {
  final String key; // "<imageOptionId>|<lowercased text value>"
  final String label; // "Red - S"
  final ImageOption imageOption;
  final String? textValue;
  bool active;
  final TextEditingController stockCtrl;
  final TextEditingController priceCtrl;

  VariationCombo({
    required this.key,
    required this.label,
    required this.imageOption,
    this.textValue,
    this.active = true,
    required this.stockCtrl,
    required this.priceCtrl,
  });
}

// Screen entry point

/// Create a product, or edit one when [product] is given.
/// Pops with `true` when something was saved.
class SellerAddProductScreen extends StatefulWidget {
  final ProductDetailModel? product;

  /// New products only: reopen the draft saved on this device, if any.
  final bool restoreDraft;

  const SellerAddProductScreen({super.key, this.product, this.restoreDraft = true});

  @override
  State<SellerAddProductScreen> createState() => _SellerAddProductScreenState();
}

class _SellerAddProductScreenState extends State<SellerAddProductScreen> with TickerProviderStateMixin {
  int _currentStep = 0;
  late final PageController _pageController;

  // Step 0 – Basic Info
  final _productNameCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();
  String? _selectedCategory;
  final List<String> _keywords = [];
  final _keywordCtrl = TextEditingController();
  late final List<dynamic> _imagePaths = List.filled(_photoSlots, null);
  final ImagePicker _picker = ImagePicker();
  late final List<String?> _uploadedUrls = List.filled(_photoSlots, null);

  /// Products saved before the 8-photo limit keep all their photos.
  int get _photoSlots {
    final existing = widget.product?.imageUrls.length ?? 0;
    return existing > _kMaxPhotos ? existing : _kMaxPhotos;
  }

  final Set<int> _uploading = {};
  final UploadService _uploadService = UploadService();
  final ProductService _productService = ProductService();
  bool _isPublishing = false;

  // Step 1 – Pricing
  final _moqCtrl = TextEditingController(text: '1');
  String _unitType = 'Pieces [pcs]';
  final List<Map<String, TextEditingController>> _bulkTiers = [];
  // Stock for products without variations (variants have their own).
  final _stockCtrl = TextEditingController();
  // Sample Order
  bool _enableSamplePrice = false;
  final _samplePriceCtrl = TextEditingController();
  bool _sampleAvailable = true;

  /// Prices are always in Bangladeshi taka.
  static const String _currency = 'BDT';

  bool get _isEditing => widget.product != null;

  // Step 2 – Variations
  bool _hasVariations = false;
  final TextEditingController _typeAName = TextEditingController();
  final List<ImageOption> _imageOptions = [];
  bool _hasTypeB = false;
  final TextEditingController _typeBName = TextEditingController();
  final List<String> _typeBOptions = [];
  List<VariationCombo> _combos = [];
  String? _defaultComboKey;
  int _nextImageOptionId = 1;
  int? _tooManyCombosCount;

  @override
  void initState() {
    super.initState();
    // Categories and units come from Supabase; no-op once loaded.
    context.read<CategoryProvider>().load();
    _pageController = PageController();
    final product = widget.product;
    if (product != null) {
      _prefill(product);
    } else {
      _bulkTiers.add(_newTier());
    }
    _typeAName.addListener(_onVariationStateChanged);
    _typeBName.addListener(_onVariationStateChanged);
    for (final c in [_productNameCtrl, _descriptionCtrl, _moqCtrl, _stockCtrl, _samplePriceCtrl]) {
      c.addListener(_onFormChanged);
    }
    for (final t in _bulkTiers) {
      _listenTier(t);
    }
    if (!_isEditing && widget.restoreDraft) _restoreDraft();
  }

  bool _lastHasContent = false;

  /// Rebuild so red messages clear as soon as a field is fixed, and the
  /// Save draft button appears once something is filled in.
  void _onFormChanged() {
    if (!mounted) return;
    final hasContent = _hasContent;
    if (_showErrorsFor.isNotEmpty || hasContent != _lastHasContent) {
      _lastHasContent = hasContent;
      setState(() {});
    }
  }

  Map<String, TextEditingController> _listenTier(Map<String, TextEditingController> t) {
    for (final c in t.values) {
      c.addListener(_onFormChanged);
    }
    return t;
  }

  static Map<String, TextEditingController> _newTier({String min = '', String max = '', String price = ''}) => {
    'minQty': TextEditingController(text: min),
    'maxQty': TextEditingController(text: max),
    'price': TextEditingController(text: price),
  };

  /// 450.0 → "450", 12.5 → "12.5"
  static String _numText(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// Loads an existing product into the form (edit mode).
  void _prefill(ProductDetailModel p) {
    _productNameCtrl.text = p.name;
    _descriptionCtrl.text = p.description ?? '';
    _selectedCategory = p.category;
    _keywords.addAll(p.keywords);
    for (var i = 0; i < p.imageUrls.length && i < _imagePaths.length; i++) {
      _imagePaths[i] = p.imageUrls[i];
      _uploadedUrls[i] = p.imageUrls[i];
    }

    _moqCtrl.text = '${p.moq}';
    if (p.unit.trim().isNotEmpty) _unitType = p.unit;
    _stockCtrl.text = p.stock?.toString() ?? '';
    _enableSamplePrice = p.sampleEnabled;
    _samplePriceCtrl.text = p.samplePrice == null ? '' : _numText(p.samplePrice!);
    _sampleAvailable = p.sampleAvailable;
    for (final t in p.priceTiers) {
      _bulkTiers.add(_newTier(min: '${t.minQty}', max: t.maxQty?.toString() ?? '', price: _numText(t.price)));
    }
    if (_bulkTiers.isEmpty) _bulkTiers.add(_newTier());

    if (p.variants.isEmpty || p.variationTypes.isEmpty) return;

    // Rebuild Variation 1 options (with images) and Variation 2 values from
    // the saved variants, then copy stock/price onto the generated combos.
    final typeA = p.variationTypes.first;
    final typeB = p.variationTypes.length > 1 ? p.variationTypes[1] : null;
    _hasVariations = true;
    _typeAName.text = typeA;
    final optionsByName = <String, ImageOption>{};
    for (final v in p.variants) {
      final name = v.attributes[typeA]?.trim() ?? '';
      if (name.isEmpty || optionsByName.containsKey(name.toLowerCase())) continue;
      final opt = ImageOption(
        id: _nextImageOptionId++,
        nameCtrl: TextEditingController(text: name),
        localPath: v.imageUrl,
        uploadedUrl: v.imageUrl,
      );
      opt.nameCtrl.addListener(_onVariationStateChanged);
      optionsByName[name.toLowerCase()] = opt;
      _imageOptions.add(opt);
    }
    if (typeB != null) {
      _hasTypeB = true;
      _typeBName.text = typeB;
      for (final v in p.variants) {
        final value = v.attributes[typeB]?.trim() ?? '';
        if (value.isNotEmpty && !_typeBOptions.any((o) => o.toLowerCase() == value.toLowerCase())) {
          _typeBOptions.add(value);
        }
      }
    }
    _regenerateCombos();

    final variantsByKey = <String, ProductVariantModel>{};
    for (final v in p.variants) {
      final opt = optionsByName[(v.attributes[typeA] ?? '').trim().toLowerCase()];
      if (opt == null) continue;
      final b = typeB == null ? '' : (v.attributes[typeB] ?? '').trim().toLowerCase();
      variantsByKey['${opt.id}|$b'] = v;
    }
    for (final combo in _combos) {
      final v = variantsByKey[combo.key];
      if (v == null) {
        combo.active = false; // combination the seller didn't sell before
        continue;
      }
      combo.stockCtrl.text = v.stock?.toString() ?? '';
      combo.priceCtrl.text = _numText(v.price);
      if (v.isDefault) _defaultComboKey = combo.key;
    }
    _ensureValidDefaultCombo();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _productNameCtrl.dispose();
    _descriptionCtrl.dispose();
    _keywordCtrl.dispose();
    _moqCtrl.dispose();
    _stockCtrl.dispose();
    _samplePriceCtrl.dispose();
    for (final t in _bulkTiers) {
      t['minQty']!.dispose();
      t['maxQty']!.dispose();
      t['price']!.dispose();
    }
    _typeAName.removeListener(_onVariationStateChanged);
    _typeAName.dispose();
    _typeBName.removeListener(_onVariationStateChanged);
    _typeBName.dispose();
    for (final opt in _imageOptions) {
      opt.nameCtrl.removeListener(_onVariationStateChanged);
      opt.nameCtrl.dispose();
    }
    for (final c in _combos) {
      c.stockCtrl.dispose();
      c.priceCtrl.dispose();
    }
    super.dispose();
  }

  /// Steps whose missing fields are shown in red (after a Continue attempt).
  final Set<int> _showErrorsFor = {};

  /// Moves to [step]. Going forward needs every step before it complete:
  /// the first one with a problem is shown instead, with its fields marked.
  void _goToStep(int step) {
    if (step < 0 || step > 2) return;
    for (var s = _currentStep; s < step; s++) {
      final problem = _stepProblem(s);
      if (problem != null) {
        setState(() => _showErrorsFor.add(s));
        if (s != _currentStep) _animateTo(s);
        _warn(problem);
        return;
      }
    }
    _animateTo(step);
  }

  void _animateTo(int step) {
    FocusScope.of(context).unfocus();
    setState(() => _currentStep = step);
    _pageController.animateToPage(step, duration: const Duration(milliseconds: 350), curve: Curves.easeInOutCubic);
  }

  void _warn(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
  }

  // ── Required fields ───────────────────────────────────────────────────────

  String? get _nameError => _productNameCtrl.text.trim().isEmpty ? 'Enter a product name' : null;
  String? get _categoryError => _selectedCategory == null ? 'Choose a category' : null;
  String? get _photosError {
    if (_uploadedUrls.any((u) => u != null)) return null;
    return _uploading.isNotEmpty ? 'Wait for the photo to finish uploading' : 'Add at least one photo';
  }

  String? get _moqError {
    final moq = int.tryParse(_moqCtrl.text.trim());
    return moq == null || moq < 1 ? 'Enter 1 or more' : null;
  }

  String? get _samplePriceError {
    if (!_enableSamplePrice) return null;
    final price = double.tryParse(_samplePriceCtrl.text.trim());
    return price == null || price <= 0 ? 'Enter the sample price' : null;
  }

  /// Price tiers with values, or an error. Fully empty rows are ignored.
  /// The last tier has no maximum ("and above"); a missing "To" on another
  /// row is taken as one less than the next row's "From".
  ({List<Map<String, dynamic>> tiers, String? error}) _parseTiers() {
    final tiers = <Map<String, dynamic>>[];
    for (final t in _bulkTiers) {
      final minText = t['minQty']!.text.trim();
      final maxText = t['maxQty']!.text.trim();
      final priceText = t['price']!.text.trim();
      if (minText.isEmpty && maxText.isEmpty && priceText.isEmpty) continue;
      final minQty = int.tryParse(minText);
      final maxQty = maxText.isEmpty ? null : int.tryParse(maxText);
      final price = double.tryParse(priceText);
      if (minQty == null || minQty < 1 || price == null || price <= 0 || (maxText.isNotEmpty && maxQty == null)) {
        return (tiers: tiers, error: 'Each price row needs a From quantity and a unit price');
      }
      tiers.add({'min_qty': minQty, 'max_qty': maxQty, 'price': price});
    }
    if (tiers.isEmpty) return (tiers: tiers, error: 'Add at least one price');
    tiers.sort((a, b) => (a['min_qty'] as int).compareTo(b['min_qty'] as int));
    for (var i = 0; i < tiers.length; i++) {
      final min = tiers[i]['min_qty'] as int;
      if (i == tiers.length - 1) {
        tiers[i]['max_qty'] = null; // "and above"
        continue;
      }
      final nextMin = tiers[i + 1]['min_qty'] as int;
      if (nextMin <= min) {
        return (tiers: tiers, error: 'Two price rows start at $min. Each "From" must be higher than the one before');
      }
      final max = (tiers[i]['max_qty'] as int?) ?? nextMin - 1;
      if (max < min) return (tiers: tiers, error: '"To" must be at least "From" ($min)');
      if (max >= nextMin) {
        return (
          tiers: tiers,
          error: 'Rows overlap: $min–$max and the next row from $nextMin. Lower "To" or raise "From"',
        );
      }
      tiers[i]['max_qty'] = max;
    }
    return (tiers: tiers, error: null);
  }

  /// First thing missing on [step], or null when it's complete.
  String? _stepProblem(int step) => switch (step) {
    0 => _nameError ?? _categoryError ?? _photosError,
    1 => _moqError ?? _parseTiers().error ?? _samplePriceError,
    2 => _uploading.isNotEmpty ? 'Wait for photos to finish uploading' : _validateVariations(),
    _ => null,
  };

  Future<void> _onPublish() async {
    if (_isPublishing) return;
    for (var s = 0; s <= 2; s++) {
      final problem = _stepProblem(s);
      if (problem != null) {
        setState(() => _showErrorsFor.add(s));
        if (s != _currentStep) _animateTo(s);
        return _warn(problem);
      }
    }
    void warn(String msg) => _warn(msg);

    final urls = _uploadedUrls.whereType<String>().toList();
    final moq = int.parse(_moqCtrl.text.trim());
    final tiers = _parseTiers().tiers;
    final double? samplePrice = _enableSamplePrice ? double.parse(_samplePriceCtrl.text.trim()) : null;

    final description = _descriptionCtrl.text.trim();

    setState(() => _isPublishing = true);
    try {
      final payload = <String, dynamic>{
        'name': _productNameCtrl.text.trim(),
        'description': description.isEmpty ? null : description,
        'category': _selectedCategory,
        'keywords': _keywords,
        'image_urls': urls,
        'moq': moq,
        'unit': _unitType,
        'currency': _currency,
        'sample_enabled': _enableSamplePrice,
        'sample_price': samplePrice,
        'sample_available': _enableSamplePrice && _sampleAvailable,
        'stock': null, // stock isn't tracked
        'price_tiers': tiers,
        'variants': _buildVariationsPayload(),
      };
      final product = widget.product;
      if (product != null) {
        await _productService.updateProduct(product.id, payload);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Product updated')));
        Navigator.pop(context, true);
      } else {
        await _productService.createProduct(payload);
        await _deleteDraft();
        if (!mounted) return;
        setState(() => _closing = true);
        _showSuccessSheet();
      }
    } catch (e) {
      if (!mounted) return;
      warn(_isEditing ? 'Could not save changes: $e' : 'Publish failed: $e');
    } finally {
      if (mounted) setState(() => _isPublishing = false);
    }
  }

  // ── Draft (new products only; kept on this device) ──────────────────────

  /// Set once the seller chose to leave (or published), so the screen can close.
  bool _closing = false;

  /// When the form was filled from a saved draft (shows a banner).
  DateTime? _draftSavedAt;

  String? get _draftKey {
    final id = context.read<AuthProvider>().seller?.id;
    return id == null ? null : 'product_draft_v1:$id';
  }

  /// Anything the seller typed or picked (the defaults don't count).
  bool get _hasContent {
    bool filled(TextEditingController c) => c.text.trim().isNotEmpty;
    return filled(_productNameCtrl) ||
        filled(_descriptionCtrl) ||
        _selectedCategory != null ||
        _keywords.isNotEmpty ||
        _imagePaths.any((p) => p != null) ||
        (_moqCtrl.text.trim() != '1' && filled(_moqCtrl)) ||
        filled(_stockCtrl) ||
        _bulkTiers.any((t) => t.values.any(filled)) ||
        _enableSamplePrice ||
        _hasVariations;
  }

  Map<String, dynamic> _draftJson() => {
    'saved_at': DateTime.now().toIso8601String(),
    'name': _productNameCtrl.text,
    'description': _descriptionCtrl.text,
    'category': _selectedCategory,
    'keywords': _keywords,
    // Only photos that finished uploading can be restored.
    'images': _uploadedUrls.whereType<String>().toList(),
    'moq': _moqCtrl.text,
    'unit': _unitType,
    'currency': _currency,
    'stock': _stockCtrl.text,
    'tiers': [
      for (final t in _bulkTiers) {'min': t['minQty']!.text, 'max': t['maxQty']!.text, 'price': t['price']!.text},
    ],
    'sample_enabled': _enableSamplePrice,
    'sample_price': _samplePriceCtrl.text,
    'sample_available': _sampleAvailable,
    'has_variations': _hasVariations,
    'type_a': _typeAName.text,
    'options': [
      for (final o in _imageOptions) {'id': o.id, 'name': o.nameCtrl.text, 'image': o.uploadedUrl},
    ],
    'has_type_b': _hasTypeB,
    'type_b': _typeBName.text,
    'type_b_options': _typeBOptions,
    'combos': {
      for (final c in _combos) c.key: {'stock': c.stockCtrl.text, 'price': c.priceCtrl.text, 'active': c.active},
    },
    'default_combo': _defaultComboKey,
  };

  Future<bool> _saveDraft() async {
    final key = _draftKey;
    if (key == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(key, jsonEncode(_draftJson()));
    } catch (_) {
      return false;
    }
  }

  Future<void> _deleteDraft() async {
    final key = _draftKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {}
  }

  Future<void> _restoreDraft() async {
    final key = _draftKey;
    if (key == null) return;
    Map<String, dynamic>? draft;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw != null) draft = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return; // unreadable draft: start fresh
    }
    if (draft == null || !mounted || _hasContent) return;
    _applyDraft(draft);
  }

  void _applyDraft(Map<String, dynamic> d) {
    String str(String k) => d[k] as String? ?? '';
    _productNameCtrl.text = str('name');
    _descriptionCtrl.text = str('description');
    _selectedCategory = d['category'] as String?;
    _keywords
      ..clear()
      ..addAll(((d['keywords'] as List?) ?? const []).map((e) => '$e'));
    final images = ((d['images'] as List?) ?? const []).map((e) => '$e').toList();
    for (var i = 0; i < _imagePaths.length; i++) {
      final url = i < images.length ? images[i] : null;
      _imagePaths[i] = url;
      _uploadedUrls[i] = url;
    }
    _moqCtrl.text = str('moq').isEmpty ? '1' : str('moq');
    if (str('unit').isNotEmpty) _unitType = str('unit');
    _stockCtrl.text = str('stock');
    for (final t in _bulkTiers) {
      for (final c in t.values) {
        c.dispose();
      }
    }
    _bulkTiers.clear();
    for (final t in (d['tiers'] as List?) ?? const []) {
      final m = t as Map<String, dynamic>;
      _bulkTiers.add(
        _listenTier(
          _newTier(min: m['min'] as String? ?? '', max: m['max'] as String? ?? '', price: m['price'] as String? ?? ''),
        ),
      );
    }
    if (_bulkTiers.isEmpty) _bulkTiers.add(_listenTier(_newTier()));
    _enableSamplePrice = d['sample_enabled'] == true;
    _samplePriceCtrl.text = str('sample_price');
    _sampleAvailable = d['sample_available'] != false;

    if (d['has_variations'] == true) {
      _hasVariations = true;
      _typeAName.text = str('type_a');
      for (final o in (d['options'] as List?) ?? const []) {
        final m = o as Map<String, dynamic>;
        final id = (m['id'] as num?)?.toInt() ?? _nextImageOptionId;
        if (id >= _nextImageOptionId) _nextImageOptionId = id + 1;
        final image = m['image'] as String?;
        final opt = ImageOption(
          id: id,
          nameCtrl: TextEditingController(text: m['name'] as String? ?? ''),
          localPath: image,
          uploadedUrl: image,
        );
        opt.nameCtrl.addListener(_onVariationStateChanged);
        _imageOptions.add(opt);
      }
      _hasTypeB = d['has_type_b'] == true;
      _typeBName.text = str('type_b');
      _typeBOptions.addAll(((d['type_b_options'] as List?) ?? const []).map((e) => '$e'));
      _regenerateCombos();
      final saved = (d['combos'] as Map?) ?? const {};
      for (final c in _combos) {
        final v = saved[c.key];
        if (v is! Map) continue;
        c.stockCtrl.text = v['stock'] as String? ?? '';
        c.priceCtrl.text = v['price'] as String? ?? '';
        c.active = v['active'] != false;
      }
      _defaultComboKey = d['default_combo'] as String?;
      _ensureValidDefaultCombo();
    }
    setState(() {
      _draftSavedAt = DateTime.tryParse(str('saved_at'));
      _lastHasContent = _hasContent;
    });
  }

  /// Clears the form and forgets the saved draft.
  Future<void> _startOver() async {
    await _deleteDraft();
    if (!mounted) return;
    _hasVariations = false;
    _regenerateCombos(); // disposes the combinations
    for (final opt in _imageOptions) {
      opt.nameCtrl.removeListener(_onVariationStateChanged);
      opt.nameCtrl.dispose();
    }
    _imageOptions.clear();
    _typeBOptions.clear();
    _hasTypeB = false;
    _typeAName.clear();
    _typeBName.clear();
    _productNameCtrl.clear();
    _descriptionCtrl.clear();
    _keywordCtrl.clear();
    _stockCtrl.clear();
    _samplePriceCtrl.clear();
    _moqCtrl.text = '1';
    for (final t in _bulkTiers) {
      for (final c in t.values) {
        c.dispose();
      }
    }
    _bulkTiers
      ..clear()
      ..add(_listenTier(_newTier()));
    setState(() {
      _selectedCategory = null;
      _keywords.clear();
      for (var i = 0; i < _imagePaths.length; i++) {
        _imagePaths[i] = null;
        _uploadedUrls[i] = null;
      }
      _uploading.clear();
      _unitType = 'Pieces [pcs]';
      _enableSamplePrice = false;
      _sampleAvailable = true;
      _showErrorsFor.clear();
      _draftSavedAt = null;
      _lastHasContent = false;
    });
    _animateTo(0);
  }

  /// Saves the draft and closes the screen.
  Future<void> _saveDraftAndClose() async {
    final ok = await _saveDraft();
    if (!mounted) return;
    if (!ok) {
      _warn('Could not save the draft');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _closing = true);
    Navigator.pop(context);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Draft saved. Tap Add product to continue it.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Back / close on a new product with something filled in.
  Future<void> _onCloseRequested() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Save as a draft?',
                style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Finish it later. The draft is kept on this device.',
                style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 13.5),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx, 'save'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kGold,
                    foregroundColor: _kTextPrimary,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('Save draft', style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 15)),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, 'discard'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _kDanger,
                    side: const BorderSide(color: _kBorder),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('Discard', style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 15)),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                style: TextButton.styleFrom(foregroundColor: _kTextPrimary),
                child: Text('Keep editing', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'save') {
      await _saveDraftAndClose();
    } else if (choice == 'discard') {
      await _deleteDraft();
      if (!mounted) return;
      setState(() => _closing = true);
      Navigator.pop(context);
    }
  }

  void _showSuccessSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => _PublishSuccessSheet(
        onDone: () {
          Navigator.pop(context); // close the sheet
          Navigator.pop(context, true); // back to the product list
        },
      ),
    );
  }

  // keyword helpers
  void _addKeyword(String kw) {
    final t = kw.trim();
    if (t.isEmpty) return;
    if (_keywords.any((k) => k.toLowerCase() == t.toLowerCase())) {
      _keywordCtrl.clear();
      return;
    }
    if (_keywords.length >= 20) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('You can add up to 20 keywords'), behavior: SnackBarBehavior.floating),
        );
      return;
    }
    setState(() => _keywords.add(t));
    _keywordCtrl.clear();
  }

  void _removeKeyword(String kw) => setState(() => _keywords.remove(kw));

  // image helpers
  Future<void> _handleImageTap(int i) async {
    if (_imagePaths[i] != null) {
      _showImagePreviewDialog(i);
    } else {
      await _pickImageForSlot(i);
    }
  }

  Future<void> _pickImageForSlot(int i) async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600);
    if (image == null) return;

    setState(() {
      _imagePaths[i] = image.path;
      _uploadedUrls[i] = null;
      _uploading.add(i);
    });

    try {
      final url = await _uploadService.uploadImage(image);
      if (!mounted) return;
      setState(() => _uploadedUrls[i] = url);
      debugPrint('Uploaded: $url');
    } catch (e) {
      if (!mounted) return;
      setState(() => _imagePaths[i] = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Upload failed: $e')));
    } finally {
      if (mounted) setState(() => _uploading.remove(i));
    }
  }

  void _showImagePreviewDialog(int i) {
    showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(16),
          child: Stack(
            alignment: Alignment.center,
            children: [
              InteractiveViewer(
                child: ClipRRect(borderRadius: BorderRadius.circular(16), child: _getImageWidget(_imagePaths[i])),
              ),
              Positioned(
                top: 10,
                right: 10,
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.edit,
                        color: Colors.white,
                        shadows: [Shadow(blurRadius: 10, color: Colors.black)],
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                        _pickImageForSlot(i);
                      },
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete,
                        color: Colors.redAccent,
                        shadows: [Shadow(blurRadius: 10, color: Colors.black)],
                      ),
                      onPressed: () {
                        setState(() {
                          _imagePaths[i] = null;
                          _uploadedUrls[i] = null;
                        });
                        Navigator.pop(context);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _getImageWidget(dynamic imagePath) {
    if (imagePath is Uint8List) {
      return Image.memory(imagePath, fit: BoxFit.contain);
    } else if (kIsWeb || _isRemote(imagePath)) {
      return Image.network(imagePath as String, fit: BoxFit.contain);
    } else {
      return Image.file(File(imagePath as String), fit: BoxFit.contain);
    }
  }

  // bulk tier helpers
  /// New price row; its "From" starts right after the previous row's "To".
  void _addBulkTier() {
    final tier = _listenTier(_newTier());
    if (_bulkTiers.isNotEmpty) {
      final prevMax = int.tryParse(_bulkTiers.last['maxQty']!.text.trim());
      if (prevMax != null) tier['minQty']!.text = '${prevMax + 1}';
    }
    setState(() => _bulkTiers.add(tier));
  }

  void _removeBulkTier(int i) {
    final t = _bulkTiers.removeAt(i);
    t['minQty']!.dispose();
    t['maxQty']!.dispose();
    t['price']!.dispose();
    setState(() {});
  }

  // variation helpers
  String get _currencyPrefix {
    switch (_currency) {
      case 'USD':
        return '\$ ';
      case 'EUR':
        return '€ ';
      case 'GBP':
        return '£ ';
      case 'BDT':
      default:
        return '৳ ';
    }
  }

  void _onVariationStateChanged() {
    _regenerateCombos();
    if (mounted) setState(() {});
  }

  void _onToggleVariations(bool value) {
    setState(() {
      _hasVariations = value;
      if (value) {
        if (_imageOptions.isEmpty) {
          final opt = ImageOption(id: _nextImageOptionId++, nameCtrl: TextEditingController());
          opt.nameCtrl.addListener(_onVariationStateChanged);
          _imageOptions.add(opt);
        }
        _regenerateCombos();
      }
    });
  }

  void _addImageOption() {
    if (_imageOptions.length >= 10) return;
    final opt = ImageOption(id: _nextImageOptionId++, nameCtrl: TextEditingController());
    opt.nameCtrl.addListener(_onVariationStateChanged);
    setState(() {
      _imageOptions.add(opt);
      _regenerateCombos();
    });
  }

  void _removeImageOption(ImageOption opt) {
    opt.nameCtrl.removeListener(_onVariationStateChanged);
    opt.nameCtrl.dispose();
    setState(() {
      _imageOptions.remove(opt);
      _regenerateCombos();
    });
  }

  Future<void> _pickImageForOption(ImageOption opt) async {
    try {
      final XFile? image = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1200);
      if (image == null) return;
      if (!mounted) return;

      setState(() {
        opt.localPath = image.path;
        opt.uploadedUrl = null;
        opt.uploading = true;
      });

      try {
        final url = await _uploadService.uploadImage(image);
        if (!mounted) return;
        setState(() {
          opt.uploadedUrl = url;
          opt.uploading = false;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          opt.localPath = null;
          opt.uploadedUrl = null;
          opt.uploading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Upload failed: $e')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not pick image: $e')));
    }
  }

  void _clearImageForOption(ImageOption opt) {
    setState(() {
      opt.localPath = null;
      opt.uploadedUrl = null;
      opt.uploading = false;
    });
  }

  void _onAddVariation2() {
    setState(() {
      _hasTypeB = true;
      if (_typeBName.text.trim().isEmpty) _typeBName.text = 'Size';
      _regenerateCombos();
    });
  }

  void _onRemoveVariation2() {
    setState(() {
      _hasTypeB = false;
      _typeBName.clear();
      _typeBOptions.clear();
      _regenerateCombos();
    });
  }

  void _addTypeBOption(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    if (_typeBOptions.length >= _kMaxSizes) return;
    if (_typeBOptions.any((o) => o.toLowerCase() == trimmed.toLowerCase())) {
      return;
    }
    setState(() {
      _typeBOptions.add(trimmed);
      _regenerateCombos();
    });
  }

  void _removeTypeBOption(String value) {
    setState(() {
      _typeBOptions.remove(value);
      _regenerateCombos();
    });
  }

  void _applyToAllVariants(String priceText, String stockText) {
    final priceVal = double.tryParse(priceText.trim());
    final stockVal = int.tryParse(stockText.trim());

    bool changed = false;
    for (final c in _combos) {
      if (!c.active) continue;
      if (priceVal != null && priceVal > 0) {
        c.priceCtrl.text = priceText.trim();
        changed = true;
      }
      if (stockVal != null && stockVal >= 0) {
        c.stockCtrl.text = stockText.trim();
        changed = true;
      }
    }
    if (changed) {
      setState(() {});
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Applied to all active variants'), duration: Duration(seconds: 2)));
    }
  }

  void _ensureValidDefaultCombo() {
    final activeCombos = _combos.where((c) => c.active).toList();
    if (activeCombos.isEmpty) {
      _defaultComboKey = null;
    } else if (_defaultComboKey == null || !activeCombos.any((c) => c.key == _defaultComboKey)) {
      _defaultComboKey = activeCombos.first.key;
    }
  }

  void _regenerateCombos() {
    if (!_hasVariations) {
      for (final c in _combos) {
        c.stockCtrl.dispose();
        c.priceCtrl.dispose();
      }
      _combos = [];
      _defaultComboKey = null;
      _tooManyCombosCount = null;
      return;
    }

    final validA = <ImageOption>[];
    final seenANames = <String>{};
    for (final opt in _imageOptions) {
      final name = opt.nameCtrl.text.trim();
      if (name.isEmpty) continue;
      final lower = name.toLowerCase();
      if (seenANames.contains(lower)) continue;
      seenANames.add(lower);
      validA.add(opt);
    }

    final validB = <String>[];
    final seenBNames = <String>{};
    if (_hasTypeB) {
      for (final val in _typeBOptions) {
        final name = val.trim();
        if (name.isEmpty) continue;
        final lower = name.toLowerCase();
        if (seenBNames.contains(lower)) continue;
        seenBNames.add(lower);
        validB.add(name);
      }
    }

    final bool useB = _hasTypeB && validB.isNotEmpty;
    final int totalCount = useB ? validA.length * validB.length : validA.length;
    _tooManyCombosCount = totalCount > 60 ? totalCount : null;

    final List<({ImageOption optA, String? valB})> pairs = [];
    if (useB) {
      for (final a in validA) {
        for (final b in validB) {
          if (pairs.length < 60) {
            pairs.add((optA: a, valB: b));
          }
        }
      }
    } else {
      for (final a in validA) {
        if (pairs.length < 60) {
          pairs.add((optA: a, valB: null));
        }
      }
    }

    String defaultPrice = '';
    if (_bulkTiers.isNotEmpty) {
      final pText = _bulkTiers.first['price']?.text.trim() ?? '';
      if (double.tryParse(pText) != null) {
        defaultPrice = pText;
      }
    }

    final oldMap = {for (final c in _combos) c.key: c};
    final List<VariationCombo> newCombos = [];

    for (final pair in pairs) {
      final a = pair.optA;
      final b = pair.valB;
      final bLower = (b ?? '').toLowerCase();
      final key = '${a.id}|$bLower';
      final label = b != null && b.isNotEmpty ? '${a.nameCtrl.text.trim()} - $b' : a.nameCtrl.text.trim();

      if (oldMap.containsKey(key)) {
        final existing = oldMap.remove(key)!;
        newCombos.add(
          VariationCombo(
            key: key,
            label: label,
            imageOption: a,
            textValue: b,
            active: existing.active,
            stockCtrl: existing.stockCtrl,
            priceCtrl: existing.priceCtrl,
          ),
        );
      } else {
        newCombos.add(
          VariationCombo(
            key: key,
            label: label,
            imageOption: a,
            textValue: b,
            active: true,
            stockCtrl: TextEditingController(text: ''),
            priceCtrl: TextEditingController(text: defaultPrice),
          ),
        );
      }
    }

    for (final unused in oldMap.values) {
      unused.stockCtrl.dispose();
      unused.priceCtrl.dispose();
    }

    _combos = newCombos;
    _ensureValidDefaultCombo();
  }

  /// Variation 1 no longer asks for a type name (Color, Style...); sellers
  /// just add a photo and a name per option. Products saved earlier keep
  /// their original type name.
  String get _typeAKey {
    final t = _typeAName.text.trim();
    return t.isEmpty ? 'Variation' : t;
  }

  /// The second variation is sizes; older products keep their own name.
  String get _typeBKey {
    final t = _typeBName.text.trim();
    return t.isEmpty ? 'Size' : t;
  }

  // ignore: unused_element
  String? _validateVariations() {
    if (!_hasVariations) return null;
    final aName = _typeAKey;
    if (_imageOptions.isEmpty) return 'Add at least one option';
    for (final opt in _imageOptions) {
      if (opt.nameCtrl.text.trim().isEmpty) {
        return 'Every option needs a name';
      }
      if (opt.uploading) {
        return 'Please wait for all variation images to finish uploading';
      }
      if (opt.uploadedUrl == null || opt.uploadedUrl!.trim().isEmpty) {
        return 'Every option needs a photo';
      }
    }
    if (_hasTypeB) {
      final bName = _typeBKey;
      if (_typeBOptions.isEmpty) {
        return 'Pick at least one size, or remove the Size section';
      }
      if (aName.toLowerCase() == bName.toLowerCase()) {
        return 'The variation and $bName cannot have the same name';
      }
    }
    final activeCombos = _combos.where((c) => c.active).toList();
    if (activeCombos.isEmpty) {
      return 'At least one variation combination must be active';
    }
    for (final c in activeCombos) {
      final p = double.tryParse(c.priceCtrl.text.trim());
      if (p == null || p <= 0) {
        return 'Invalid price for combination "${c.label}"';
      }
    }
    return null;
  }

  // ignore: unused_element
  List<Map<String, dynamic>> _buildVariationsPayload() {
    if (!_hasVariations) return [];
    final payload = <Map<String, dynamic>>[];
    final typeAName = _typeAKey;
    final typeBName = _hasTypeB ? _typeBKey : null;

    for (final combo in _combos) {
      if (!combo.active) continue;
      final attrs = <String, String>{typeAName: combo.imageOption.nameCtrl.text.trim()};
      if (typeBName != null && combo.textValue != null && combo.textValue!.isNotEmpty) {
        attrs[typeBName] = combo.textValue!;
      }
      final price = double.tryParse(combo.priceCtrl.text.trim()) ?? 0.0;
      payload.add({
        'attributes': attrs,
        'image_url': combo.imageOption.uploadedUrl ?? '',
        'stock': null, // stock isn't tracked
        'price': price,
        'is_default': combo.key == _defaultComboKey,
      });
    }
    return payload;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _isEditing || _closing || !_hasContent,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onCloseRequested();
      },
      child: _buildScaffold(),
    );
  }

  Widget _buildDraftBanner() {
    final at = _draftSavedAt!;
    final when = MaterialLocalizations.of(context).formatShortMonthDay(at);
    final time = TimeOfDay.fromDateTime(at).format(context);
    return Container(
      color: _kGoldSoft,
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Continuing your draft from $when, $time',
              style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 13),
            ),
          ),
          TextButton(
            onPressed: _startOver,
            style: TextButton.styleFrom(foregroundColor: _kTextPrimary),
            child: Text(
              'Start over',
              style: GoogleFonts.inter(fontWeight: FontWeight.w600, decoration: TextDecoration.underline),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScaffold() {
    return Scaffold(
      backgroundColor: _kBg,
      body: Column(
        children: [
          _buildTopBar(),
          _buildStepIndicator(),
          if (_draftSavedAt != null && !_isEditing) _buildDraftBanner(),
          Expanded(
            child: PageView(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _BasicInfoStep(
                  nameError: _showErrorsFor.contains(0) ? _nameError : null,
                  categoryError: _showErrorsFor.contains(0) ? _categoryError : null,
                  photosError: _showErrorsFor.contains(0) ? _photosError : null,
                  productNameCtrl: _productNameCtrl,
                  descriptionCtrl: _descriptionCtrl,
                  selectedCategory: _selectedCategory,
                  categories: context.watch<CategoryProvider>().categories,
                  categoryImage: context.read<CategoryProvider>().imageFor,
                  keywords: _keywords,
                  keywordCtrl: _keywordCtrl,
                  imagePaths: _imagePaths,
                  onCategoryChanged: (v) => setState(() => _selectedCategory = v),
                  onAddKeyword: _addKeyword,
                  onRemoveKeyword: _removeKeyword,
                  uploading: _uploading,
                  onImageTap: _handleImageTap,
                  onRemoveImage: (i) => setState(() {
                    _imagePaths[i] = null;
                    _uploadedUrls[i] = null;
                  }),
                ),
                _PricingStep(
                  moqError: _showErrorsFor.contains(1) ? _moqError : null,
                  tiersError: _showErrorsFor.contains(1) ? _parseTiers().error : null,
                  samplePriceError: _showErrorsFor.contains(1) ? _samplePriceError : null,
                  moqCtrl: _moqCtrl,
                  unitType: _unitType,
                  units: context.watch<CategoryProvider>().units,
                  bulkTiers: _bulkTiers,
                  enableSamplePrice: _enableSamplePrice,
                  samplePriceCtrl: _samplePriceCtrl,
                  sampleAvailable: _sampleAvailable,
                  currency: _currency,
                  onUnitTypeChanged: (v) => setState(() => _unitType = v),
                  onAddTier: _addBulkTier,
                  onRemoveTier: _removeBulkTier,
                  onToggleSamplePrice: (v) => setState(() => _enableSamplePrice = v),
                  onToggleSampleAvailable: (v) => setState(() => _sampleAvailable = v),
                ),
                _VariationsStep(
                  errorText: _showErrorsFor.contains(2) ? _stepProblem(2) : null,
                  hasVariations: _hasVariations,
                  typeAName: _typeAName,
                  imageOptions: _imageOptions,
                  hasTypeB: _hasTypeB,
                  typeBName: _typeBName,
                  typeBOptions: _typeBOptions,
                  combos: _combos,
                  defaultComboKey: _defaultComboKey,
                  currencyPrefix: _currencyPrefix,
                  tooManyCombosCount: _tooManyCombosCount,
                  onToggleVariations: _onToggleVariations,
                  onAddImageOption: _addImageOption,
                  onRemoveImageOption: _removeImageOption,
                  onPickImageForOption: _pickImageForOption,
                  onClearImageForOption: _clearImageForOption,
                  onAddVariation2: _onAddVariation2,
                  onRemoveVariation2: _onRemoveVariation2,
                  onAddTypeBOption: _addTypeBOption,
                  onRemoveTypeBOption: _removeTypeBOption,
                  onApplyToAll: _applyToAllVariants,
                  onToggleComboActive: (combo, active) {
                    setState(() {
                      combo.active = active;
                      _ensureValidDefaultCombo();
                    });
                  },
                  onDefaultComboChanged: (key) {
                    setState(() => _defaultComboKey = key);
                  },
                ),
              ],
            ),
          ),
          _buildBottomBar(),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    return Container(
      color: _kGold,
      padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top + 6, left: 6, right: 6, bottom: 6),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close_rounded, color: _kTextPrimary, size: 22),
              onPressed: () => Navigator.maybePop(context),
            ),
          ),
          Text(
            _isEditing ? 'Edit product' : 'Post a product',
            style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 16, fontWeight: FontWeight.w700),
          ),
          if (!_isEditing && _hasContent)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _isPublishing ? null : _saveDraftAndClose,
                style: TextButton.styleFrom(foregroundColor: _kTextPrimary),
                child: Text('Save draft', style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14)),
              ),
            ),
        ],
      ),
    );
  }

  static const _stepNames = ['Basic info', 'Pricing', 'Variations'];

  /// (1) Basic info ── (2) Pricing ── (3) Variations. Done steps show a tick.
  Widget _buildStepIndicator() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _kBorder)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          for (var i = 0; i < _stepNames.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Container(
                  height: 1.5,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  color: i <= _currentStep ? _kGold : _kBorder,
                ),
              ),
            _StepLabel(
              number: i + 1,
              label: _stepNames[i],
              done: i < _currentStep,
              active: i == _currentStep,
              onTap: () => _goToStep(i),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final isFirst = _currentStep == 0;
    final isLast = _currentStep == _stepNames.length - 1;
    final label = isLast ? (_isEditing ? 'Save changes' : 'Publish product') : 'Continue';
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _kBorder)),
      ),
      padding: EdgeInsets.only(left: 16, right: 16, top: 12, bottom: MediaQuery.of(context).padding.bottom + 12),
      child: Row(
        children: [
          if (!isFirst) ...[
            SizedBox(
              height: 50,
              child: OutlinedButton(
                onPressed: _isPublishing ? null : () => _goToStep(_currentStep - 1),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _kTextPrimary,
                  side: const BorderSide(color: _kBorder),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text('Back', style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 15)),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: SizedBox(
              height: 50,
              child: ElevatedButton(
                onPressed: _isPublishing ? null : (isLast ? _onPublish : () => _goToStep(_currentStep + 1)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kGold,
                  foregroundColor: _kTextPrimary,
                  disabledBackgroundColor: _kGold.withValues(alpha: 0.6),
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _isPublishing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.2, color: _kTextPrimary),
                      )
                    : Text(label, style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 15)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepLabel extends StatelessWidget {
  final int number;
  final String label;
  final bool done;
  final bool active;
  final VoidCallback onTap;

  const _StepLabel({
    required this.number,
    required this.label,
    required this.done,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final filled = done || active;
    return Semantics(
      button: true,
      selected: active,
      label: 'Step $number: $label${done ? ', done' : ''}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: filled ? _kGold : Colors.white,
                  border: filled ? null : Border.all(color: const Color(0xFFD6D3D1)),
                ),
                child: done
                    ? const Icon(Icons.check_rounded, size: 14, color: _kTextPrimary)
                    : Text(
                        '$number',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: active ? _kTextPrimary : _kTextSecondary,
                        ),
                      ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: filled ? FontWeight.w600 : FontWeight.w400,
                  color: filled ? _kTextPrimary : _kTextSecondary,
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
// STEP 0 – Basic Info
// ─────────────────────────────────────────────────────────────────────────────
class _BasicInfoStep extends StatelessWidget {
  final TextEditingController productNameCtrl;
  final TextEditingController descriptionCtrl;
  final String? selectedCategory;
  final List<String> categories;
  final String? Function(String category)? categoryImage;
  final List<String> keywords;
  final TextEditingController keywordCtrl;
  final List<dynamic> imagePaths;
  final Set<int> uploading;
  final ValueChanged<String?> onCategoryChanged;
  final ValueChanged<String> onAddKeyword;
  final ValueChanged<String> onRemoveKeyword;
  final ValueChanged<int> onImageTap;
  final ValueChanged<int>? onRemoveImage;
  final String? nameError;
  final String? categoryError;
  final String? photosError;

  const _BasicInfoStep({
    this.nameError,
    this.categoryError,
    this.photosError,
    required this.productNameCtrl,
    required this.descriptionCtrl,
    required this.selectedCategory,
    required this.categories,
    this.categoryImage,
    required this.keywords,
    required this.keywordCtrl,
    required this.imagePaths,
    this.uploading = const {},
    required this.onCategoryChanged,
    required this.onAddKeyword,
    required this.onRemoveKeyword,
    required this.onImageTap,
    this.onRemoveImage,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _SectionCard(
          title: 'Photos',
          subtitle: 'Up to ${imagePaths.length} photos. The first one is the cover.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [_buildPhotos(), if (photosError != null) _ErrorLine(photosError!)],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: 'Basic information',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _FieldLabel(label: 'Product name', required: true),
              _StyledTextField(
                controller: productNameCtrl,
                hint: 'e.g. Industrial Strength Packaging Tape',
                errorText: nameError,
              ),
              const SizedBox(height: 16),
              const _FieldLabel(label: 'Category', required: true),
              _StyledDropdown(
                hint: 'Select a category',
                value: selectedCategory,
                // Keep a product's current category even if it was removed from the list.
                items: [
                  ...categories,
                  if (selectedCategory != null &&
                      !categories.any((c) => c.toLowerCase() == selectedCategory!.toLowerCase()))
                    selectedCategory!,
                ],
                imageFor: categoryImage,
                errorText: categoryError,
                onChanged: onCategoryChanged,
              ),
              const SizedBox(height: 16),
              const _FieldLabel(label: 'Description'),
              _StyledTextField(controller: descriptionCtrl, hint: 'Key features, materials and uses', maxLines: 4),
              const SizedBox(height: 16),
              const _FieldLabel(label: 'Keywords'),
              _KeywordsField(
                keywords: keywords,
                controller: keywordCtrl,
                onAdd: onAddKeyword,
                onRemove: onRemoveKeyword,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Photos in order, then an Add tile, then empty tiles to fill the row.
  /// The first photo is the cover.
  Widget _buildPhotos() {
    final filled = [
      for (var i = 0; i < imagePaths.length; i++)
        if (imagePaths[i] != null) i,
    ];
    final firstEmpty = imagePaths.indexWhere((p) => p == null);
    final tiles = <Widget>[
      for (final i in filled)
        _PhotoTile(
          imagePath: imagePaths[i],
          isCover: i == filled.first,
          uploading: uploading.contains(i),
          onTap: () => onImageTap(i),
          onRemove: onRemoveImage == null ? null : () => onRemoveImage!(i),
        ),
      if (firstEmpty != -1) _AddPhotoTile(onTap: () => onImageTap(firstEmpty)),
    ];
    const perRow = 4;
    final total = tiles.length <= perRow ? perRow : ((tiles.length + perRow - 1) ~/ perRow) * perRow;
    while (tiles.length < total) {
      tiles.add(
        DecoratedBox(
          decoration: BoxDecoration(color: _kTile, borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
    return GridView.count(
      crossAxisCount: perRow,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: tiles,
    );
  }
}

class _AddPhotoTile extends StatelessWidget {
  final VoidCallback onTap;
  const _AddPhotoTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Add photo',
      child: GestureDetector(
        onTap: onTap,
        child: CustomPaint(
          foregroundPainter: _DashedBorderPainter(
            color: const Color(0xFFD6D3D1),
            strokeWidth: 1,
            dash: 4,
            gap: 3,
            radius: 12,
          ),
          child: Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.add, color: _kTextPrimary, size: 20),
                const SizedBox(height: 2),
                Text(
                  'Add',
                  style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  final dynamic imagePath;
  final bool isCover;
  final bool uploading;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  const _PhotoTile({
    required this.imagePath,
    required this.isCover,
    required this.uploading,
    required this.onTap,
    this.onRemove,
  });

  ImageProvider get _image {
    if (imagePath is Uint8List) return MemoryImage(imagePath as Uint8List);
    if (kIsWeb || _isRemote(imagePath)) return NetworkImage(imagePath as String);
    return FileImage(File(imagePath as String));
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image(
              image: _image,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const ColoredBox(color: _kTile),
            ),
            if (uploading)
              const ColoredBox(
                color: Color(0x88FFFFFF),
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: _kTextPrimary),
                  ),
                ),
              ),
            if (isCover)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: const Color(0xB3000000),
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    'Cover',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            if (onRemove != null && !uploading)
              Positioned(
                top: 3,
                right: 3,
                child: Semantics(
                  button: true,
                  label: 'Remove photo',
                  child: GestureDetector(
                    onTap: onRemove,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: const BoxDecoration(color: Color(0xCC000000), shape: BoxShape.circle),
                      child: const Icon(Icons.close_rounded, size: 13, color: Colors.white),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// STEP 1 – Pricing
// ─────────────────────────────────────────────────────────────────────────────
class _PricingStep extends StatelessWidget {
  final TextEditingController moqCtrl;

  /// With variations, stock is entered per variant instead.
  final String unitType;
  final List<String> units;
  final List<Map<String, TextEditingController>> bulkTiers;
  final bool enableSamplePrice;
  final TextEditingController samplePriceCtrl;
  final bool sampleAvailable;
  final String currency;
  final ValueChanged<String> onUnitTypeChanged;
  final VoidCallback onAddTier;
  final ValueChanged<int> onRemoveTier;
  final ValueChanged<bool> onToggleSamplePrice;
  final ValueChanged<bool> onToggleSampleAvailable;
  final String? moqError;
  final String? tiersError;
  final String? samplePriceError;

  const _PricingStep({
    this.moqError,
    this.tiersError,
    this.samplePriceError,
    required this.moqCtrl,
    required this.unitType,
    required this.units,
    required this.bulkTiers,
    required this.enableSamplePrice,
    required this.samplePriceCtrl,
    required this.sampleAvailable,
    required this.currency,
    required this.onUnitTypeChanged,
    required this.onAddTier,
    required this.onRemoveTier,
    required this.onToggleSamplePrice,
    required this.onToggleSampleAvailable,
  });

  String get _symbol => _currencySymbol(currency);

  @override
  Widget build(BuildContext context) {
    // Keep a product's current unit even if it was removed from the list.
    final unitChoices = [...units, if (!units.contains(unitType)) unitType];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        _SectionCard(
          title: 'Minimum order',
          subtitle: 'The smallest quantity a buyer can order.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _FieldLabel(label: 'Quantity', required: true),
                        _StyledTextField(
                          controller: moqCtrl,
                          hint: 'e.g. 10',
                          keyboardType: TextInputType.number,
                          errorText: moqError,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _FieldLabel(label: 'Unit'),
                        _StyledDropdown(
                          hint: 'Unit',
                          value: unitType,
                          items: unitChoices,
                          onChanged: (v) {
                            if (v != null) onUnitTypeChanged(v);
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: 'Bulk pricing',
          subtitle: 'Set a lower unit price for larger orders.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (bulkTiers.isNotEmpty)
                Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: _kBorder),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                        decoration: const BoxDecoration(
                          color: _kField,
                          borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                        ),
                        child: Row(
                          children: [
                            const Expanded(flex: 3, child: _TierHeader('From')),
                            const SizedBox(width: 8),
                            const Expanded(flex: 3, child: _TierHeader('To')),
                            const SizedBox(width: 8),
                            const Expanded(flex: 5, child: _TierHeader('Unit price')),
                          ],
                        ),
                      ),
                      for (var i = 0; i < bulkTiers.length; i++) ...[
                        const Divider(height: 1, thickness: 1, color: _kBorder),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: _TierTextField(controller: bulkTiers[i]['minQty']!, hint: 'Min'),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 3,
                                // The last row has no maximum: it covers every larger order.
                                child: i == bulkTiers.length - 1
                                    ? const Padding(
                                        padding: EdgeInsets.symmetric(vertical: 12),
                                        child: Text(
                                          'and above',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: _kTextSecondary,
                                          ),
                                        ),
                                      )
                                    : _TierTextField(controller: bulkTiers[i]['maxQty']!, hint: 'Max'),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 5,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: _TierTextField(
                                        controller: bulkTiers[i]['price']!,
                                        hint: '0',
                                        prefixText: '$_symbol ',
                                        decimal: true,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Remove tier',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => onRemoveTier(i),
                                      icon: const Icon(Icons.delete_outline_rounded, size: 20, color: _kTextSecondary),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (tiersError != null) _ErrorLine(tiersError!),
              if (bulkTiers.isNotEmpty) const SizedBox(height: 14),
              _AddButton(label: 'Add tier', onPressed: onAddTier),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SectionCard(
          title: 'Sample order',
          subtitle: 'Let buyers order a sample before buying in bulk.',
          trailing: _Toggle(value: enableSamplePrice, onChanged: onToggleSamplePrice, semanticLabel: 'Sample order'),
          child: !enableSamplePrice
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _FieldLabel(label: 'Sample price per unit'),
                    _StyledTextField(
                      controller: samplePriceCtrl,
                      hint: 'e.g. 600',
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      prefixText: '$_symbol ',
                      errorText: samplePriceError,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Sample available',
                            style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 14, fontWeight: FontWeight.w500),
                          ),
                        ),
                        _Toggle(
                          value: sampleAvailable,
                          onChanged: onToggleSampleAvailable,
                          semanticLabel: 'Sample available',
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

String _currencySymbol(String currency) => switch (currency) {
  'USD' => '\$',
  'EUR' => '€',
  'GBP' => '£',
  _ => '৳',
};

class _TierHeader extends StatelessWidget {
  final String text;
  const _TierHeader(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.4),
  );
}

class _TierTextField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String? prefixText;
  final bool decimal;
  const _TierTextField({required this.controller, required this.hint, this.prefixText, this.decimal = false});

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: _kBorder),
    );
    return TextField(
      controller: controller,
      keyboardType: decimal ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.number,
      style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 13.5),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.inter(color: _kTextMuted, fontSize: 13.5),
        prefixText: prefixText,
        prefixStyle: GoogleFonts.inter(color: _kTextSecondary, fontSize: 13.5),
        isDense: true,
        filled: true,
        fillColor: _kField,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        enabledBorder: border,
        focusedBorder: border.copyWith(borderSide: const BorderSide(color: _kTextPrimary, width: 1.2)),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// STEP 2 – Variations
// ─────────────────────────────────────────────────────────────────────────────

class _VariationsStep extends StatefulWidget {
  final bool hasVariations;
  final TextEditingController typeAName;
  final List<ImageOption> imageOptions;
  final bool hasTypeB;
  final TextEditingController typeBName;
  final List<String> typeBOptions;
  final List<VariationCombo> combos;
  final String? defaultComboKey;
  final String currencyPrefix;
  final int? tooManyCombosCount;
  final ValueChanged<bool> onToggleVariations;
  final VoidCallback onAddImageOption;
  final ValueChanged<ImageOption> onRemoveImageOption;
  final ValueChanged<ImageOption> onPickImageForOption;
  final ValueChanged<ImageOption> onClearImageForOption;
  final VoidCallback onAddVariation2;
  final VoidCallback onRemoveVariation2;
  final ValueChanged<String> onAddTypeBOption;
  final ValueChanged<String> onRemoveTypeBOption;
  final void Function(String, String) onApplyToAll;
  final void Function(VariationCombo, bool) onToggleComboActive;
  final ValueChanged<String?> onDefaultComboChanged;
  final String? errorText;

  const _VariationsStep({
    this.errorText,
    required this.hasVariations,
    required this.typeAName,
    required this.imageOptions,
    required this.hasTypeB,
    required this.typeBName,
    required this.typeBOptions,
    required this.combos,
    required this.defaultComboKey,
    required this.currencyPrefix,
    required this.tooManyCombosCount,
    required this.onToggleVariations,
    required this.onAddImageOption,
    required this.onRemoveImageOption,
    required this.onPickImageForOption,
    required this.onClearImageForOption,
    required this.onAddVariation2,
    required this.onRemoveVariation2,
    required this.onAddTypeBOption,
    required this.onRemoveTypeBOption,
    required this.onApplyToAll,
    required this.onToggleComboActive,
    required this.onDefaultComboChanged,
  });

  @override
  State<_VariationsStep> createState() => _VariationsStepState();
}

class _VariationsStepState extends State<_VariationsStep> {
  bool _isCombosExpanded = false;
  bool _isAddingTypeBOption = false;
  late final TextEditingController _newTypeBOptionCtrl;
  late final TextEditingController _applyPriceCtrl;

  @override
  void initState() {
    super.initState();
    _newTypeBOptionCtrl = TextEditingController();
    _applyPriceCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _newTypeBOptionCtrl.dispose();
    _applyPriceCtrl.dispose();
    super.dispose();
  }

  Widget _buildThumb(dynamic imagePath) {
    if (imagePath is Uint8List) {
      return Image.memory(imagePath, fit: BoxFit.cover);
    } else if (kIsWeb || _isRemote(imagePath)) {
      return Image.network(
        imagePath as String,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Icon(Icons.image_outlined, color: _kTextMuted, size: 20),
      );
    } else {
      return Image.file(
        File(imagePath as String),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Icon(Icons.image_outlined, color: _kTextMuted, size: 20),
      );
    }
  }

  String _buildSummaryText() {
    final count = widget.combos.length;
    final comboWord = count == 1 ? 'combination' : 'combinations';

    final aRaw = widget.typeAName.text.trim();
    final aName = aRaw.isNotEmpty ? aRaw : 'Option';
    final aPlural = aName.endsWith('s') || aName.endsWith('S') ? aName : '${aName}s';

    final validACount = widget.imageOptions
        .map((o) => o.nameCtrl.text.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .length;

    if (widget.hasTypeB && widget.typeBOptions.isNotEmpty) {
      final bRaw = widget.typeBName.text.trim();
      final bName = bRaw.isNotEmpty ? bRaw : 'Attribute';
      final bPlural = bName.endsWith('s') || bName.endsWith('S') ? bName : '${bName}s';
      final validBCount = widget.typeBOptions.map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().length;
      return '$count $comboWord: $validACount $aPlural × $validBCount $bPlural';
    } else {
      return '$count $comboWord from $validACount $aPlural';
    }
  }

  void _submitNewTypeBOption() {
    final val = _newTypeBOptionCtrl.text.trim();
    if (val.isNotEmpty) {
      widget.onAddTypeBOption(val);
      _newTypeBOptionCtrl.clear();
    }
    setState(() => _isAddingTypeBOption = false);
  }

  @override
  Widget build(BuildContext context) {
    final displayedCombos = _isCombosExpanded ? widget.combos : widget.combos.take(5).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        if (widget.errorText != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Text(widget.errorText!, style: GoogleFonts.inter(color: _kDanger, fontSize: 13)),
          ),
          const SizedBox(height: 12),
        ],
        _SectionCard(
          title: 'Variations',
          subtitle: 'Colours, sizes or other options buyers can choose.',
          trailing: _Toggle(
            value: widget.hasVariations,
            onChanged: widget.onToggleVariations,
            semanticLabel: 'Product has variations',
          ),
          child: Text(
            widget.hasVariations
                ? 'Turn off if the product has only one version.'
                : 'Turn on if buyers choose a colour, size or model.',
            style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 13),
          ),
        ),
        if (widget.hasVariations) ...[
          const SizedBox(height: 12),
          _buildVariationOne(),
          const SizedBox(height: 12),
          if (widget.hasTypeB) ...[
            _buildVariationTwo(),
            const SizedBox(height: 12),
            // With sizes each variation × size gets its own price; a single
            // variation is priced next to each option. The first option is
            // shown to buyers first.
            _buildStockAndPrice(displayedCombos),
          ] else
            _buildAddSizes(),
        ],
      ],
    );
  }

  // ── Variation 1: options with images ──────────────────────────────────────

  Widget _buildVariationOne() {
    return _SectionCard(
      title: 'Variation',
      subtitle: 'With images',
      trailing: const _Pill('Required'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _OptionsLabel(),
          if (widget.imageOptions.isNotEmpty)
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: _kBorder),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < widget.imageOptions.length; i++) ...[
                    if (i > 0) const Divider(height: 1, thickness: 1, color: _kBorder),
                    _buildImageOptionRow(widget.imageOptions[i]),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 12),
          _AddButton(label: 'Add option', onPressed: widget.imageOptions.length < 10 ? widget.onAddImageOption : null),
        ],
      ),
    );
  }

  Widget _buildImageOptionRow(ImageOption opt) {
    final hasImage = opt.localPath != null;
    final missingName = opt.nameCtrl.text.trim().isEmpty;
    // With a single variation each option is one combo, so its price can sit
    // right next to the photo and name.
    VariationCombo? combo;
    if (!widget.hasTypeB) {
      for (final c in widget.combos) {
        if (c.imageOption.id == opt.id) {
          combo = c;
          break;
        }
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: hasImage ? 'Remove option image' : 'Add option image',
            child: GestureDetector(
              onTap: () => hasImage ? widget.onClearImageForOption(opt) : widget.onPickImageForOption(opt),
              child: SizedBox(
                width: 42,
                height: 42,
                child: hasImage
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _buildThumb(opt.localPath),
                            if (opt.uploading)
                              const ColoredBox(
                                color: Color(0x88FFFFFF),
                                child: Center(
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: _kTextPrimary),
                                  ),
                                ),
                              )
                            else
                              const Align(
                                alignment: Alignment.topRight,
                                child: Padding(
                                  padding: EdgeInsets.all(2),
                                  child: CircleAvatar(
                                    radius: 7,
                                    backgroundColor: Color(0xCC000000),
                                    child: Icon(Icons.close_rounded, size: 10, color: Colors.white),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      )
                    : CustomPaint(
                        foregroundPainter: _DashedBorderPainter(
                          color: const Color(0xFFD6D3D1),
                          strokeWidth: 1,
                          dash: 3,
                          gap: 3,
                          radius: 8,
                        ),
                        child: Container(
                          decoration: BoxDecoration(color: _kField, borderRadius: BorderRadius.circular(8)),
                          child: const Icon(Icons.add_photo_alternate_outlined, size: 18, color: _kTextSecondary),
                        ),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: opt.nameCtrl,
              style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'e.g. Black',
                hintStyle: GoogleFonts.inter(color: _kTextMuted, fontSize: 14),
                border: InputBorder.none,
                isDense: true,
                helperText: missingName && hasImage ? 'Add a name' : null,
                helperStyle: GoogleFonts.inter(color: _kGoldDeep, fontSize: 11),
              ),
            ),
          ),
          if (!widget.hasTypeB) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 104,
              child: TextField(
                controller: combo?.priceCtrl,
                enabled: combo != null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 14, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: 'Price',
                  hintStyle: GoogleFonts.inter(color: _kTextMuted, fontSize: 14),
                  prefixText: widget.currencyPrefix,
                  prefixStyle: GoogleFonts.inter(color: _kTextSecondary, fontSize: 14),
                  isDense: true,
                  filled: true,
                  fillColor: _kField,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: _kBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: _kBorder),
                  ),
                ),
              ),
            ),
          ],
          IconButton(
            tooltip: 'Remove option',
            onPressed: () => widget.onRemoveImageOption(opt),
            icon: const Icon(Icons.delete_outline_rounded, size: 20, color: _kTextSecondary),
          ),
        ],
      ),
    );
  }

  // ── Variation 2: text options ─────────────────────────────────────────────

  Widget _buildAddSizes() {
    return _AddButton(label: 'Add sizes', onPressed: widget.onAddVariation2);
  }

  bool _hasSize(String size) => widget.typeBOptions.any((o) => o.toLowerCase() == size.toLowerCase());

  void _toggleSize(String size) {
    final existing = widget.typeBOptions.where((o) => o.toLowerCase() == size.toLowerCase());
    if (existing.isNotEmpty) {
      widget.onRemoveTypeBOption(existing.first);
    } else {
      widget.onAddTypeBOption(size);
    }
  }

  static bool _isNumberSize(String size) => RegExp(r'^\d').hasMatch(size.trim());

  /// Asks for a size the presets don't have and adds it.
  Future<void> _addCustomSize(bool number) async {
    final ctrl = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          number ? 'Add number size' : 'Add size',
          style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: number ? TextInputType.number : TextInputType.text,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(hintText: number ? 'e.g. 46' : 'e.g. 5XL, Free size'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFADB2A), foregroundColor: _kTextPrimary),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    final size = value?.trim() ?? '';
    if (size.isEmpty || !mounted) return;
    if (!_hasSize(size)) widget.onAddTypeBOption(size);
  }

  Widget _buildSizePresets(String title, List<String> presets, {required bool number}) {
    final full = widget.typeBOptions.length >= _kMaxSizes;
    // Custom sizes join the row they look like: starting with a digit →
    // number sizes, anything else → letter sizes.
    final custom = widget.typeBOptions.where(
      (o) =>
          !presets.any((p) => p.toLowerCase() == o.toLowerCase()) &&
          !(number ? _kLetterSizes : _kNumberSizes).any((p) => p.toLowerCase() == o.toLowerCase()) &&
          _isNumberSize(o) == number,
    );
    final sizes = [...presets, ...custom];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final size in sizes)
              FilterChip(
                label: Text(size),
                selected: _hasSize(size),
                showCheckmark: false,
                onSelected: !_hasSize(size) && full ? null : (_) => _toggleSize(size),
                selectedColor: const Color(0xFFFADB2A),
                backgroundColor: Colors.white,
                side: BorderSide(color: _hasSize(size) ? const Color(0xFFFADB2A) : _kBorder),
                labelStyle: GoogleFonts.inter(
                  color: _kTextPrimary,
                  fontSize: 13.5,
                  fontWeight: _hasSize(size) ? FontWeight.w700 : FontWeight.w500,
                ),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                visualDensity: VisualDensity.compact,
              ),
            ActionChip(
              avatar: const Icon(Icons.add, size: 16, color: _kTextPrimary),
              label: const Text('Add'),
              onPressed: full ? null : () => _addCustomSize(number),
              backgroundColor: Colors.white,
              side: const BorderSide(color: _kBorder),
              labelStyle: GoogleFonts.inter(color: _kTextPrimary, fontSize: 13.5, fontWeight: FontWeight.w600),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildVariationTwo() {
    final isSize = widget.typeBName.text.trim().isEmpty || widget.typeBName.text.trim().toLowerCase() == 'size';
    return _SectionCard(
      title: isSize ? 'Size' : widget.typeBName.text.trim(),
      subtitle: isSize ? 'Tap the sizes you sell' : 'Text options',
      trailing: TextButton(
        onPressed: widget.onRemoveVariation2,
        style: TextButton.styleFrom(
          foregroundColor: _kDanger,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        child: Text('Remove', style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isSize) ...[
            _buildSizePresets('Letter sizes', _kLetterSizes, number: false),
            const SizedBox(height: 14),
            _buildSizePresets('Number sizes', _kNumberSizes, number: true),
          ] else ...[
            const _OptionsLabel(),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final item in widget.typeBOptions)
                  _Chip(label: item, onRemove: () => widget.onRemoveTypeBOption(item)),
              ],
            ),
            if (widget.typeBOptions.isNotEmpty) const SizedBox(height: 12),
            if (_isAddingTypeBOption)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _newTypeBOptionCtrl,
                      autofocus: true,
                      style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 14),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submitNewTypeBOption(),
                      decoration: InputDecoration(
                        hintText: 'e.g. Large',
                        hintStyle: GoogleFonts.inter(color: _kTextMuted, fontSize: 14),
                        isDense: true,
                        filled: true,
                        fillColor: _kField,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: _kBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: _kTextPrimary, width: 1.2),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _submitNewTypeBOption,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _kTextPrimary,
                      side: const BorderSide(color: _kBorder),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text('Add', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
                  ),
                ],
              )
            else
              _AddButton(
                label: 'Add option',
                onPressed: widget.typeBOptions.length < _kMaxSizes
                    ? () => setState(() => _isAddingTypeBOption = true)
                    : null,
              ),
          ],
        ],
      ),
    );
  }

  // ── Stock & price per combination ─────────────────────────────────────────

  Widget _buildStockAndPrice(List<VariationCombo> displayedCombos) {
    return _SectionCard(
      title: 'Price',
      subtitle: _buildSummaryText(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _FieldLabel(label: 'Same price for all'),
                    _StyledTextField(
                      controller: _applyPriceCtrl,
                      hint: '0',
                      prefixText: widget.currencyPrefix,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 48,
                child: OutlinedButton(
                  onPressed: () => widget.onApplyToAll(_applyPriceCtrl.text, ''),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _kTextPrimary,
                    side: const BorderSide(color: _kBorder),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('Apply', style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14)),
                ),
              ),
            ],
          ),
          if (widget.tooManyCombosCount != null) ...[
            const SizedBox(height: 12),
            Text(
              'Too many combinations (${widget.tooManyCombosCount}). The limit is 60.',
              style: GoogleFonts.inter(color: _kDanger, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 14),
          if (widget.combos.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              decoration: BoxDecoration(color: _kField, borderRadius: BorderRadius.circular(12)),
              child: Text(
                'Combinations appear here once options are named.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 13),
              ),
            )
          else ...[
            for (final combo in displayedCombos) ...[_buildComboRow(combo), const SizedBox(height: 8)],
            if (widget.combos.length > 5)
              TextButton(
                onPressed: () => setState(() => _isCombosExpanded = !_isCombosExpanded),
                style: TextButton.styleFrom(foregroundColor: _kTextPrimary),
                child: Text(
                  _isCombosExpanded ? 'Show less' : 'Show all ${widget.combos.length} combinations',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildComboRow(VariationCombo combo) {
    final thumb = combo.imageOption.localPath;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: _kBorder),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Opacity(
                opacity: combo.active ? 1 : 0.5,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: thumb != null ? _buildThumb(thumb) : const ColoredBox(color: _kTile),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  combo.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: combo.active ? _kTextPrimary : _kTextSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
              ),
              Text(combo.active ? 'On sale' : 'Hidden', style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 12)),
              _Toggle(
                value: combo.active,
                onChanged: (v) => widget.onToggleComboActive(combo, v),
                semanticLabel: '${combo.label} on sale',
              ),
            ],
          ),
          if (widget.hasTypeB) ...[
            const SizedBox(height: 10),
            Opacity(
              opacity: combo.active ? 1 : 0.5,
              child: IgnorePointer(
                ignoring: !combo.active,
                child: _StyledTextField(
                  controller: combo.priceCtrl,
                  hint: 'Price',
                  prefixText: widget.currencyPrefix,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OptionsLabel extends StatelessWidget {
  const _OptionsLabel();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(
        TextSpan(
          style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 13.5, fontWeight: FontWeight.w600),
          children: [
            const TextSpan(text: 'Options'),
            TextSpan(
              text: ' · 1 to 10',
              style: GoogleFonts.inter(color: _kTextSecondary, fontWeight: FontWeight.w400),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  const _Pill(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: _kTile, borderRadius: BorderRadius.circular(6)),
      child: Text(
        text,
        style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Reusable sub-widgets
// ─────────────────────────────────────────────────────────────────────────────

/// White card: a header (title, optional subtitle and trailing widget), a
/// divider, then the body.
class _SectionCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? child;

  const _SectionCard({required this.title, this.subtitle, this.trailing, this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _kCardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.inter(color: _kTextPrimary, fontWeight: FontWeight.w600, fontSize: 15),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 12.5)),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 12), trailing!],
              ],
            ),
          ),
          if (child != null) ...[
            const Divider(height: 1, thickness: 1, color: _kBorder),
            Padding(padding: const EdgeInsets.all(16), child: child),
          ],
        ],
      ),
    );
  }
}

/// Toggle in the app's yellow.
class _Toggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final String semanticLabel;
  const _Toggle({required this.value, required this.onChanged, required this.semanticLabel});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      child: Switch(
        value: value,
        onChanged: onChanged,
        activeThumbColor: Colors.white,
        activeTrackColor: _kGold,
        inactiveThumbColor: Colors.white,
        inactiveTrackColor: const Color(0xFFE7E5E4),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

/// Outlined "+ Label" button used for Add tier / Add option.
class _AddButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const _AddButton({required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.add, size: 18),
      label: Text(label, style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13.5)),
      style: OutlinedButton.styleFrom(
        foregroundColor: _kTextPrimary,
        side: const BorderSide(color: _kBorder),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String label;
  final bool required;
  const _FieldLabel({required this.label, this.required = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RichText(
        text: TextSpan(
          style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 13.5, fontWeight: FontWeight.w600),
          children: [
            TextSpan(text: label),
            if (required)
              const TextSpan(
                text: ' *',
                style: TextStyle(color: _kDanger, fontWeight: FontWeight.bold),
              ),
          ],
        ),
      ),
    );
  }
}

class _StyledTextField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final int maxLines;
  final TextInputType? keyboardType;
  final String? prefixText;
  final String? errorText;

  const _StyledTextField({
    required this.controller,
    required this.hint,
    this.maxLines = 1,
    this.keyboardType,
    this.prefixText,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: GoogleFonts.inter(color: _kTextMuted, fontSize: 14),
        prefixText: prefixText,
        prefixStyle: GoogleFonts.inter(color: _kGoldDeep, fontWeight: FontWeight.w600),
        suffixStyle: GoogleFonts.inter(color: _kTextSecondary, fontSize: 13),
        filled: true,
        fillColor: _kField,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _kBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _kTextPrimary, width: 1.2),
        ),
        errorText: errorText,
        errorStyle: GoogleFonts.inter(color: _kDanger, fontSize: 12),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _kDanger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _kDanger, width: 1.2),
        ),
      ),
    );
  }
}

class _StyledDropdown extends StatelessWidget {
  final String hint;
  final String? value;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  /// When set, each item shows this picture (or its first letter) before the name.
  final String? Function(String item)? imageFor;
  final String? errorText;

  const _StyledDropdown({
    required this.hint,
    required this.value,
    required this.items,
    required this.onChanged,
    this.imageFor,
    this.errorText,
  });

  @override
  Widget build(BuildContext context) {
    final field = _buildField();
    if (errorText == null) return field;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [field, _ErrorLine(errorText!)]);
  }

  Widget _buildField() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      decoration: BoxDecoration(
        color: _kField,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: errorText == null ? _kBorder : _kDanger),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          hint: Text(hint, style: GoogleFonts.inter(color: _kTextMuted, fontSize: 14)),
          dropdownColor: Colors.white,
          icon: const Icon(Icons.keyboard_arrow_down_rounded, color: _kTextSecondary),
          isExpanded: true,
          style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 14),
          onChanged: onChanged,
          items: [
            for (final c in items)
              DropdownMenuItem(
                value: c,
                child: imageFor == null
                    ? Text(c)
                    : Row(
                        children: [
                          _CategoryIcon(name: c, imageUrl: imageFor!(c)),
                          const SizedBox(width: 10),
                          Expanded(child: Text(c, overflow: TextOverflow.ellipsis)),
                        ],
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Red message under a field.
class _ErrorLine extends StatelessWidget {
  final String text;
  const _ErrorLine(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6, left: 4),
    child: Text(text, style: GoogleFonts.inter(color: _kDanger, fontSize: 12)),
  );
}

/// A category's picture, or its first letter when it has none.
class _CategoryIcon extends StatelessWidget {
  final String name;
  final String? imageUrl;
  const _CategoryIcon({required this.name, this.imageUrl});

  @override
  Widget build(BuildContext context) {
    final letter = Container(
      color: _kGoldSoft,
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 26,
        height: 26,
        child: imageUrl == null
            ? letter
            : Image.network(imageUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => letter),
      ),
    );
  }
}

class _KeywordsField extends StatelessWidget {
  final List<String> keywords;
  final TextEditingController controller;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;

  const _KeywordsField({required this.keywords, required this.controller, required this.onAdd, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                maxLength: 40,
                style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 14),
                textInputAction: TextInputAction.done,
                onSubmitted: onAdd,
                decoration: InputDecoration(
                  hintText: 'Add a keyword',
                  hintStyle: GoogleFonts.inter(color: _kTextMuted, fontSize: 14),
                  counterText: '',
                  filled: true,
                  fillColor: _kField,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _kBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _kTextPrimary, width: 1.2),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 46,
              child: OutlinedButton(
                onPressed: () => onAdd(controller.text),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _kTextPrimary,
                  side: const BorderSide(color: _kBorder),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('Add', style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14)),
              ),
            ),
          ],
        ),
        if (keywords.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final kw in keywords) _Chip(label: kw, onRemove: () => onRemove(kw))],
          ),
        ],
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final VoidCallback onRemove;
  const _Chip({required this.label, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: _kGoldSoft, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 5),
          GestureDetector(
            onTap: onRemove,
            child: const Icon(Icons.close_rounded, color: _kTextSecondary, size: 14),
          ),
        ],
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double dash;
  final double gap;
  final double radius;

  _DashedBorderPainter({required this.color, this.strokeWidth = 1.5, this.dash = 6, this.gap = 4, this.radius = 16});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(strokeWidth / 2, strokeWidth / 2, size.width - strokeWidth, size.height - strokeWidth),
      Radius.circular(radius),
    );

    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics();

    for (final metric in metrics) {
      double distance = 0.0;
      while (distance < metric.length) {
        final double len = (distance + dash < metric.length) ? dash : metric.length - distance;
        final extract = metric.extractPath(distance, distance + len);
        canvas.drawPath(extract, paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.dash != dash ||
        oldDelegate.gap != gap ||
        oldDelegate.radius != radius;
  }
}

class _PublishSuccessSheet extends StatelessWidget {
  final VoidCallback onDone;
  const _PublishSuccessSheet({required this.onDone});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFFFFFFF),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Product published',
            style: GoogleFonts.inter(color: _kTextPrimary, fontWeight: FontWeight.w800, fontSize: 22),
          ),
          const SizedBox(height: 8),
          Text(
            'It is now active and visible to buyers. You can edit it or make it inactive any time from My Products.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 14, height: 1.5),
          ),
          const SizedBox(height: 28),
          ElevatedButton(
            onPressed: onDone,
            style: ElevatedButton.styleFrom(
              backgroundColor: _kGold,
              foregroundColor: Colors.black,
              minimumSize: const Size(double.infinity, 52),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text('Back to My Products', style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 15)),
          ),
        ],
      ),
    );
  }
}
