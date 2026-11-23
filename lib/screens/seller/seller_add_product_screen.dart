import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:meet_my_app_seller/models/product_detail_model.dart';
import 'package:provider/provider.dart';
import 'package:meet_my_app_seller/providers/category_provider.dart';
import 'package:meet_my_app_seller/services/upload_service.dart';
import 'package:meet_my_app_seller/services/product_service.dart';

const _kGold = Color(0xFFF7C928);
const _kGoldDeep = Color(0xFFD97706);
const _kBg = Color(0xFFF6F8FB);
const _kCardBg = Colors.white;
const _kBorder = Color(0xFFECEFF4);
const _kTextPrimary = Color(0xFF1A1D26);
const _kTextSecondary = Color(0xFF64748B);
const _kTextMuted = Color(0xFF94A3B8);
const _kDanger = Color(0xFFEF4444);

/// Saved product images are URLs; newly picked ones are local file paths.
bool _isRemote(dynamic path) => path is String && path.startsWith('http');

// Helper data classes for variations
class ImageOption {
  final int id; // unique, stable even if renamed
  final TextEditingController nameCtrl;
  String? localPath; // preview (blob url on web)
  String? uploadedUrl; // server url from UploadService
  bool uploading;

  ImageOption({
    required this.id,
    required this.nameCtrl,
    this.localPath,
    this.uploadedUrl,
    this.uploading = false,
  });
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

  const SellerAddProductScreen({super.key, this.product});

  @override
  State<SellerAddProductScreen> createState() => _SellerAddProductScreenState();
}

class _SellerAddProductScreenState extends State<SellerAddProductScreen>
    with TickerProviderStateMixin {
  int _currentStep = 0;
  late final PageController _pageController;

  // Step 0 – Basic Info
  final _productNameCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();
  String? _selectedCategory;
  final List<String> _keywords = [];
  final _keywordCtrl = TextEditingController();
  final List<dynamic> _imagePaths = List.filled(10, null);
  final ImagePicker _picker = ImagePicker();
  final List<String?> _uploadedUrls = List.filled(10, null);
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
  String _currency = 'BDT';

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
    _pageController = PageController();
    final product = widget.product;
    if (product != null) {
      _prefill(product);
    } else {
      _bulkTiers.add(_newTier());
    }
    _typeAName.addListener(_onVariationStateChanged);
    _typeBName.addListener(_onVariationStateChanged);
  }

  static Map<String, TextEditingController> _newTier({
    String min = '',
    String max = '',
    String price = '',
  }) => {
    'minQty': TextEditingController(text: min),
    'maxQty': TextEditingController(text: max),
    'price': TextEditingController(text: price),
  };

  /// 450.0 → "450", 12.5 → "12.5"
  static String _numText(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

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
    if (_PricingStep.unitOptions.contains(p.unit)) _unitType = p.unit;
    if (_PricingStep.currencies.contains(p.currency)) _currency = p.currency;
    _stockCtrl.text = p.stock?.toString() ?? '';
    _enableSamplePrice = p.sampleEnabled;
    _samplePriceCtrl.text = p.samplePrice == null ? '' : _numText(p.samplePrice!);
    _sampleAvailable = p.sampleAvailable;
    for (final t in p.priceTiers) {
      _bulkTiers.add(_newTier(
        min: '${t.minQty}',
        max: t.maxQty?.toString() ?? '',
        price: _numText(t.price),
      ));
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
        if (value.isNotEmpty &&
            !_typeBOptions.any((o) => o.toLowerCase() == value.toLowerCase())) {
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
      combo.stockCtrl.text = '${v.stock}';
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

  void _goToStep(int step) {
    if (step < 0 || step > 2) return;
    setState(() => _currentStep = step);
    _pageController.animateToPage(
      step,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOutCubic,
    );
  }

  Future<void> _onPublish() async {
    if (_isPublishing) return;

    void warn(String msg, {int? goToStep}) {
      if (goToStep != null) _goToStep(goToStep);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }

    // --- Step 0 যাচাই ---
    if (_productNameCtrl.text.trim().isEmpty) {
      return warn('Product name is required', goToStep: 0);
    }
    if (_uploading.isNotEmpty) {
      return warn('Images are still uploading, please wait');
    }
    final urls = _uploadedUrls.whereType<String>().toList();
    if (urls.isEmpty) {
      return warn('Add at least one product image', goToStep: 0);
    }

    // --- Step 1 যাচাই ---
    final moq = int.tryParse(_moqCtrl.text.trim());
    if (moq == null || moq < 1) {
      return warn('Enter a valid MOQ (1 or more)', goToStep: 1);
    }

    final tiers = <Map<String, dynamic>>[];
    for (final t in _bulkTiers) {
      final minText = t['minQty']!.text.trim();
      final maxText = t['maxQty']!.text.trim();
      final priceText = t['price']!.text.trim();

      // পুরো খালি সারি বাদ দাও
      if (minText.isEmpty && maxText.isEmpty && priceText.isEmpty) continue;

      final minQty = int.tryParse(minText);
      final maxQty = maxText.isEmpty ? null : int.tryParse(maxText);
      final price = double.tryParse(priceText);

      if (minQty == null ||
          price == null ||
          (maxText.isNotEmpty && maxQty == null)) {
        return warn(
          'Check your price tiers: Min and Price are required',
          goToStep: 1,
        );
      }
      tiers.add({'min_qty': minQty, 'max_qty': maxQty, 'price': price});
    }
    if (tiers.isEmpty) {
      return warn('Add at least one price tier', goToStep: 1);
    }

    int? stock;
    if (!_hasVariations) {
      stock = int.tryParse(_stockCtrl.text.trim());
      if (stock == null || stock < 0) {
        return warn('Enter the available stock (0 or more)', goToStep: 1);
      }
    }

    double? samplePrice;
    if (_enableSamplePrice) {
      samplePrice = double.tryParse(_samplePriceCtrl.text.trim());
      if (samplePrice == null || samplePrice <= 0) {
        return warn('Enter a valid sample price', goToStep: 1);
      }
    }
    if (_hasVariations) {
      final err = _validateVariations();
      if (err != null) {
        return warn(err, goToStep: 2);
      }
    }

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
        'stock': stock,
        'price_tiers': tiers,
        'variants': _buildVariationsPayload(),
      };
      final product = widget.product;
      if (product != null) {
        await _productService.updateProduct(product.id, payload);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Product updated')),
        );
        Navigator.pop(context, true);
      } else {
        await _productService.createProduct(payload);
        if (!mounted) return;
        _showSuccessSheet();
      }
    } catch (e) {
      if (!mounted) return;
      warn(_isEditing ? 'Could not save changes: $e' : 'Publish failed: $e');
    } finally {
      if (mounted) setState(() => _isPublishing = false);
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
    if (t.isNotEmpty && !_keywords.contains(t)) {
      setState(() => _keywords.add(t));
    }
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
    final XFile? image = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1600,
    );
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Upload failed: $e')));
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
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: _getImageWidget(_imagePaths[i]),
                ),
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
  void _addBulkTier() => setState(
    () => _bulkTiers.add({
      'minQty': TextEditingController(),
      'maxQty': TextEditingController(),
      'price': TextEditingController(),
    }),
  );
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
          final opt = ImageOption(
            id: _nextImageOptionId++,
            nameCtrl: TextEditingController(),
          );
          opt.nameCtrl.addListener(_onVariationStateChanged);
          _imageOptions.add(opt);
        }
        _regenerateCombos();
      }
    });
  }

  void _addImageOption() {
    if (_imageOptions.length >= 10) return;
    final opt = ImageOption(
      id: _nextImageOptionId++,
      nameCtrl: TextEditingController(),
    );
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
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1200,
      );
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Upload failed: $e')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not pick image: $e')));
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
    if (_typeBOptions.length >= 10) return;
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Applied to all active variants'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  void _ensureValidDefaultCombo() {
    final activeCombos = _combos.where((c) => c.active).toList();
    if (activeCombos.isEmpty) {
      _defaultComboKey = null;
    } else if (_defaultComboKey == null ||
        !activeCombos.any((c) => c.key == _defaultComboKey)) {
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
      final label = b != null && b.isNotEmpty
          ? '${a.nameCtrl.text.trim()} - $b'
          : a.nameCtrl.text.trim();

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

  // ignore: unused_element
  String? _validateVariations() {
    if (!_hasVariations) return null;
    final aName = _typeAName.text.trim();
    if (aName.isEmpty) return 'Variation 1 Type Name is required';
    if (_imageOptions.isEmpty) return 'Add at least one option for $aName';
    for (final opt in _imageOptions) {
      if (opt.nameCtrl.text.trim().isEmpty) {
        return 'All options in $aName must have a name';
      }
      if (opt.uploading) {
        return 'Please wait for all variation images to finish uploading';
      }
      if (opt.uploadedUrl == null || opt.uploadedUrl!.trim().isEmpty) {
        return 'All options in $aName must have an uploaded image';
      }
    }
    if (_hasTypeB) {
      final bName = _typeBName.text.trim();
      if (bName.isEmpty) return 'Variation 2 Type Name is required';
      if (_typeBOptions.isEmpty) {
        return 'Variation 2 must have at least one option';
      }
      if (aName.toLowerCase() == bName.toLowerCase()) {
        return 'Variation 1 and Variation 2 cannot have the same type name';
      }
    }
    final activeCombos = _combos.where((c) => c.active).toList();
    if (activeCombos.isEmpty) {
      return 'At least one variation combination must be active';
    }
    for (final c in activeCombos) {
      final s = int.tryParse(c.stockCtrl.text.trim());
      if (s == null || s < 0) {
        return 'Invalid stock for combination "${c.label}"';
      }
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
    final typeAName = _typeAName.text.trim();
    final typeBName = _hasTypeB ? _typeBName.text.trim() : null;

    for (final combo in _combos) {
      if (!combo.active) continue;
      final attrs = <String, String>{
        typeAName: combo.imageOption.nameCtrl.text.trim(),
      };
      if (typeBName != null &&
          combo.textValue != null &&
          combo.textValue!.isNotEmpty) {
        attrs[typeBName] = combo.textValue!;
      }
      final stock = int.tryParse(combo.stockCtrl.text.trim()) ?? 0;
      final price = double.tryParse(combo.priceCtrl.text.trim()) ?? 0.0;
      payload.add({
        'attributes': attrs,
        'image_url': combo.imageOption.uploadedUrl ?? '',
        'stock': stock,
        'price': price,
        'is_default': combo.key == _defaultComboKey,
      });
    }
    return payload;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      body: Column(
        children: [
          _buildTopBar(),
          _buildStepIndicator(),
          Expanded(
            child: PageView(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _BasicInfoStep(
                  productNameCtrl: _productNameCtrl,
                  descriptionCtrl: _descriptionCtrl,
                  selectedCategory: _selectedCategory,
                  categories: context.watch<CategoryProvider>().categories,
                  keywords: _keywords,
                  keywordCtrl: _keywordCtrl,
                  imagePaths: _imagePaths,
                  onCategoryChanged: (v) =>
                      setState(() => _selectedCategory = v),
                  onAddKeyword: _addKeyword,
                  onRemoveKeyword: _removeKeyword,
                  onImageTap: _handleImageTap,
                  onRemoveImage: (i) => setState(() {
                    _imagePaths[i] = null;
                    _uploadedUrls[i] = null;
                  }),
                ),
                _PricingStep(
                  moqCtrl: _moqCtrl,
                  stockCtrl: _stockCtrl,
                  hasVariations: _hasVariations,
                  unitType: _unitType,
                  bulkTiers: _bulkTiers,
                  enableSamplePrice: _enableSamplePrice,
                  samplePriceCtrl: _samplePriceCtrl,
                  sampleAvailable: _sampleAvailable,
                  currency: _currency,
                  onUnitTypeChanged: (v) => setState(() => _unitType = v),
                  onAddTier: _addBulkTier,
                  onRemoveTier: _removeBulkTier,
                  onToggleSamplePrice: (v) =>
                      setState(() => _enableSamplePrice = v),
                  onToggleSampleAvailable: (v) =>
                      setState(() => _sampleAvailable = v),
                  onCurrencyChanged: (v) => setState(() => _currency = v),
                ),
                _VariationsStep(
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
      color: Colors.white,
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 6,
        left: 8,
        right: 16,
        bottom: 12,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              icon: const Icon(
                Icons.arrow_back_rounded,
                color: _kTextPrimary,
                size: 24,
              ),
              onPressed: () => Navigator.pop(context),
            ),
          ),
          Center(
            child: Text(
              _isEditing ? 'Edit Product' : 'Post a Product',
              style: GoogleFonts.inter(
                color: _kTextPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepIndicator() {
    const steps = ['Basic Info', 'Pricing', 'Variations'];
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: _kCardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _kBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Spacer(flex: 1),
              _buildStepCircle(0),
              Expanded(
                flex: 4,
                child: Container(
                  height: 1.5,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  color: const Color(0xFFE2E8F0),
                ),
              ),
              _buildStepCircle(1),
              Expanded(
                flex: 4,
                child: Container(
                  height: 1.5,
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                  color: const Color(0xFFE2E8F0),
                ),
              ),
              _buildStepCircle(2),
              const Spacer(flex: 1),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => _goToStep(0),
                  child: Text(
                    steps[0],
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      color: _currentStep == 0
                          ? _kTextPrimary
                          : (_currentStep > 0 ? _kTextPrimary : _kTextMuted),
                      fontSize: 13,
                      fontWeight: _currentStep == 0
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => _goToStep(1),
                  child: Text(
                    steps[1],
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      color: _currentStep == 1
                          ? _kTextPrimary
                          : (_currentStep > 1 ? _kTextPrimary : _kTextMuted),
                      fontSize: 13,
                      fontWeight: _currentStep == 1
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => _goToStep(2),
                  child: Text(
                    steps[2],
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      color: _currentStep == 2
                          ? _kTextPrimary
                          : (_currentStep > 2 ? _kTextPrimary : _kTextMuted),
                      fontSize: 13,
                      fontWeight: _currentStep == 2
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStepCircle(int i) {
    final isActive = i == _currentStep;
    final isDone = i < _currentStep;
    return GestureDetector(
      onTap: () => _goToStep(i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: (isActive || isDone) ? _kGold : const Color(0xFFEDF2F7),
        ),
        child: Center(
          child: isDone
              ? const Icon(
                  Icons.check_rounded,
                  color: Color(0xFF1A1D26),
                  size: 18,
                )
              : Text(
                  '${i + 1}',
                  style: GoogleFonts.inter(
                    color: isActive ? const Color(0xFF1A1D26) : _kTextMuted,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    final isFirst = _currentStep == 0;
    final isLast = _currentStep == 2;
    final nextLabels = [
      'Next: Pricing',
      'Next: Variations',
      _isEditing ? 'Save Changes' : 'Publish',
    ];
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFECEFF4))),
      ),
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 12,
        bottom: MediaQuery.of(context).padding.bottom + 12,
      ),
      child: Row(
        children: [
          if (!isFirst) ...[
            Expanded(
              child: SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: _isPublishing
                      ? null
                      : () => _goToStep(_currentStep - 1),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: Text(
                    'Back',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _kTextSecondary,
                    side: const BorderSide(color: Color(0xFFCBD5E1)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            flex: isFirst ? 1 : 2,
            child: SizedBox(
              height: 52,
              child: ElevatedButton(
                onPressed: _isPublishing
                    ? null
                    : (isLast ? _onPublish : () => _goToStep(_currentStep + 1)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kGold,
                  foregroundColor: const Color(0xFF1A1D26),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      nextLabels[_currentStep],
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: const Color(0xFF1A1D26),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_isPublishing)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Color(0xFF1A1D26),
                        ),
                      )
                    else if (!isLast)
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: Color(0xFF1A1D26),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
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
  final List<String> keywords;
  final TextEditingController keywordCtrl;
  final List<dynamic> imagePaths;
  final ValueChanged<String?> onCategoryChanged;
  final ValueChanged<String> onAddKeyword;
  final ValueChanged<String> onRemoveKeyword;
  final ValueChanged<int> onImageTap;
  final ValueChanged<int>? onRemoveImage;

  const _BasicInfoStep({
    required this.productNameCtrl,
    required this.descriptionCtrl,
    required this.selectedCategory,
    required this.categories,
    required this.keywords,
    required this.keywordCtrl,
    required this.imagePaths,
    required this.onCategoryChanged,
    required this.onAddKeyword,
    required this.onRemoveKeyword,
    required this.onImageTap,
    this.onRemoveImage,
  });

  @override
  Widget build(BuildContext context) {
    final filledCount = imagePaths.where((p) => p != null).length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _SectionCard(
          title: 'Product Images',
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '$filledCount/10',
              style: GoogleFonts.inter(
                color: _kTextSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          subtitle: 'Add up to 10 images. The first one is the cover.',
          child: _buildImageGrid(context),
        ),
        const SizedBox(height: 16),
        _SectionCard(
          title: 'Basic Information',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _FieldLabel(label: 'Product Name', required: true),
              _StyledTextField(
                controller: productNameCtrl,
                hint: 'e.g. Industrial Strength Packaging Tape',
              ),
              const SizedBox(height: 16),
              const _FieldLabel(label: 'Category', required: true),
              _StyledDropdown(
                hint: 'Select a category',
                value: selectedCategory,
                items: categories,
                onChanged: onCategoryChanged,
              ),
              const SizedBox(height: 16),
              const _FieldLabel(label: 'Product Description'),
              _StyledTextField(
                controller: descriptionCtrl,
                hint:
                    'Describe the key features, materials, and applications...',
                maxLines: 5,
              ),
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
        const SizedBox(height: 80),
      ],
    );
  }

  Widget _buildImageGrid(BuildContext context) {
    const slotTitles = [
      'Add Cover',
      'Angle 2',
      'Angle 3',
      'Detail',
      'In Use',
      'Packaging',
      'Back View',
      'Close-up',
      'Scale / Size',
      'Extra Angle',
    ];
    const slotSubtitles = [
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
    ];

    final filledCount = imagePaths.where((p) => p != null).length;
    final visibleCount = (filledCount >= 4)
        ? (filledCount + 1).clamp(4, 10)
        : 4;

    return Column(
      children: [
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.95,
          ),
          itemCount: visibleCount,
          itemBuilder: (_, i) => _ImageSlot(
            index: i,
            isCover: i == 0,
            imagePath: imagePaths[i],
            title: slotTitles[i],
            subtitle: slotSubtitles[i],
            onTap: () => onImageTap(i),
            onRemove: imagePaths[i] != null
                ? () => onRemoveImage?.call(i)
                : null,
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// STEP 1 – Pricing
// ─────────────────────────────────────────────────────────────────────────────
class _PricingStep extends StatelessWidget {
  final TextEditingController moqCtrl;
  final TextEditingController stockCtrl;

  /// With variations, stock is entered per variant instead.
  final bool hasVariations;
  final String unitType;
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
  final ValueChanged<String> onCurrencyChanged;

  static const unitOptions = [
    'Pieces [pcs]',
    'Kilograms [kg]',
    'Grams [g]',
    'Litres [L]',
    'Metres [m]',
    'Boxes [box]',
    'Dozens [doz]',
    'Sets [set]',
  ];
  static const currencies = ['BDT', 'USD', 'EUR', 'GBP'];

  const _PricingStep({
    required this.moqCtrl,
    required this.stockCtrl,
    required this.hasVariations,
    required this.unitType,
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
    required this.onCurrencyChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _SectionCard(

          title: 'Pricing Details',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _FieldLabel(label: 'Minimum Order Quantity (MOQ)', required: true),
              _StyledTextField(
                controller: moqCtrl,
                hint: 'e.g. 10',
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 16),
              if (hasVariations)
                Text(
                  'Stock is set for each variation in the next step.',
                  style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 12),
                )
              else ...[
                const _FieldLabel(label: 'Available Stock', required: true),
                _StyledTextField(
                  controller: stockCtrl,
                  hint: 'e.g. 500',
                  keyboardType: TextInputType.number,
                ),
              ],
              const SizedBox(height: 16),
              const _FieldLabel(label: 'Unit'),
              _DarkDropdown(
                value: unitType,
                items: unitOptions,
                onChanged: (v) {
                  if (v != null) onUnitTypeChanged(v);
                },
              ),
              const SizedBox(height: 24),
              Text(
                'Bulk Pricing Tiers',
                style: GoogleFonts.inter(
                  color: _kTextPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Set different prices based on order quantity',
                style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 12),
              ),
              const SizedBox(height: 16),
              ...List.generate(
                bulkTiers.length,
                (i) => _BulkTierRow(
                  tier: bulkTiers[i],
                  index: i,
                  isLast: i == bulkTiers.length - 1,
                  onRemove: () => onRemoveTier(i),
                ),
              ),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: onAddTier,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _kGold.withValues(alpha: 0.35)),
                    color: _kGold.withValues(alpha: 0.05),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.add_rounded, color: _kGold, size: 18),
                      const SizedBox(width: 6),
                      Text(
                        'Add Price Tier',
                        style: GoogleFonts.inter(
                          color: _kGold,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Text(
                    'Sample Order',
                    style: GoogleFonts.inter(
                      color: _kTextPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'Enable',
                    style: GoogleFonts.inter(
                      color: _kTextSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Switch(
                    value: enableSamplePrice,
                    onChanged: onToggleSamplePrice,
                    activeThumbColor: _kGold,
                  ),
                ],
              ),
              if (enableSamplePrice) ...[
                const SizedBox(height: 12),
                const _FieldLabel(label: 'Sample Price (Per Unit)'),
                _StyledTextField(
                  controller: samplePriceCtrl,
                  hint: 'e.g. 600',
                  keyboardType: TextInputType.number,
                  prefixText: '${_currencySymbol(currency)} ',
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFFFF),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _kBorder),
                  ),
                  child: Row(
                    children: [
                      Text(
                        'Sample Available',
                        style: GoogleFonts.inter(
                          color: _kTextPrimary,
                          fontSize: 14,
                        ),
                      ),
                      const Spacer(),
                      Switch(
                        value: sampleAvailable,
                        onChanged: onToggleSampleAvailable,
                        activeThumbColor: _kGold,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              const _FieldLabel(label: 'Currency'),
              _DarkDropdown(
                value: currency,
                items: currencies,
                onChanged: (v) {
                  if (v != null) onCurrencyChanged(v);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 80),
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

class _DarkDropdown extends StatelessWidget {
  final String value;
  final List<String> items;
  final ValueChanged<String?> onChanged;
  const _DarkDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _kBorder),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          dropdownColor: _kCardBg,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: _kTextSecondary,
            size: 20,
          ),
          style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 14),
          onChanged: onChanged,
          items: items
              .map((i) => DropdownMenuItem(value: i, child: Text(i)))
              .toList(),
        ),
      ),
    );
  }
}

class _BulkTierRow extends StatelessWidget {
  final Map<String, TextEditingController> tier;
  final int index;
  final bool isLast;
  final VoidCallback onRemove;
  const _BulkTierRow({
    required this.tier,
    required this.index,
    required this.isLast,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _kGold.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _kGold.withValues(alpha: 0.18)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _TierTextField(controller: tier['minQty']!, hint: 'Min'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'to',
              style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 13),
            ),
          ),
          Expanded(
            child: _TierTextField(
              controller: tier['maxQty']!,
              hint: isLast ? '999+' : 'Max',
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _TierTextField(
              controller: tier['price']!,
              hint: 'Price',
              prefixText: '৳ ',
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: onRemove,
            child: Icon(
              Icons.remove_circle_outline_rounded,
              color: _kDanger.withValues(alpha: 0.70),
              size: 20,
            ),
          ),
        ],
      ),
    );
  }
}

class _TierTextField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String? prefixText;
  const _TierTextField({
    required this.controller,
    required this.hint,
    this.prefixText,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _kBorder),
      ),
      child: Row(
        children: [
          if (prefixText != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                prefixText!,
                style: GoogleFonts.inter(
                  color: _kTextSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: GoogleFonts.inter(
                  color: _kTextSecondary.withValues(alpha: 0.50),
                  fontSize: 12,
                ),
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: prefixText == null ? 10 : 4,
                  vertical: 10,
                ),
                isDense: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// STEP 2 – Variations
// ─────────────────────────────────────────────────────────────────────────────

class _DashedRectPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double gap;
  final double dash;
  final double radius;

  _DashedRectPainter({
    required this.color,
    this.strokeWidth = 1.2,
    this.dash = 5.0,
    this.gap = 3.0,
    this.radius = 12.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);

    final dashPath = Path();
    for (final metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final length = (distance + dash < metric.length)
            ? dash
            : metric.length - distance;
        dashPath.addPath(
          metric.extractPath(distance, distance + length),
          Offset.zero,
        );
        distance += dash + gap;
      }
    }
    canvas.drawPath(dashPath, paint);
  }

  @override
  bool shouldRepaint(covariant _DashedRectPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.dash != dash ||
      oldDelegate.gap != gap ||
      oldDelegate.radius != radius;
}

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

  const _VariationsStep({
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
  late final TextEditingController _applyStockCtrl;

  @override
  void initState() {
    super.initState();
    _newTypeBOptionCtrl = TextEditingController();
    _applyPriceCtrl = TextEditingController();
    _applyStockCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _newTypeBOptionCtrl.dispose();
    _applyPriceCtrl.dispose();
    _applyStockCtrl.dispose();
    super.dispose();
  }

  Widget _buildThumb(dynamic imagePath) {
    if (imagePath is Uint8List) {
      return Image.memory(imagePath, fit: BoxFit.cover);
    } else if (kIsWeb || _isRemote(imagePath)) {
      return Image.network(
        imagePath as String,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) =>
            const Icon(Icons.image_outlined, color: _kTextMuted, size: 20),
      );
    } else {
      return Image.file(
        File(imagePath as String),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) =>
            const Icon(Icons.image_outlined, color: _kTextMuted, size: 20),
      );
    }
  }

  String _buildSummaryText() {
    final count = widget.combos.length;
    final comboWord = count == 1 ? 'combination' : 'combinations';

    final aRaw = widget.typeAName.text.trim();
    final aName = aRaw.isNotEmpty ? aRaw : 'Option';
    final aPlural = aName.endsWith('s') || aName.endsWith('S')
        ? aName
        : '${aName}s';

    final validACount = widget.imageOptions
        .map((o) => o.nameCtrl.text.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .length;

    if (widget.hasTypeB && widget.typeBOptions.isNotEmpty) {
      final bRaw = widget.typeBName.text.trim();
      final bName = bRaw.isNotEmpty ? bRaw : 'Attribute';
      final bPlural = bName.endsWith('s') || bName.endsWith('S')
          ? bName
          : '${bName}s';
      final validBCount = widget.typeBOptions
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toSet()
          .length;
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
    final aName = widget.typeAName.text.trim();
    final addOptLabel = aName.isNotEmpty
        ? '+ Add $aName Option (Min 1, max 10)'
        : '+ Add Option (Min 1, max 10)';

    final bName = widget.typeBName.text.trim();
    final addTypeBChipLabel = bName.isNotEmpty
        ? '+ Add $bName'
        : '+ Add Option';

    final activeCombos = widget.combos.where((c) => c.active).toList();
    final displayedCombos = _isCombosExpanded
        ? widget.combos
        : widget.combos.take(5).toList();

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      children: [
        // 1. Card "Product Variations"
        _SectionCard(
          
          title: 'Product Variations',
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Does this product have variations?',
                  style: GoogleFonts.inter(
                    color: _kTextPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Switch(
                value: widget.hasVariations,
                onChanged: widget.onToggleVariations,
                activeThumbColor: _kGold,
              ),
            ],
          ),
        ),

        if (widget.hasVariations) ...[
          const SizedBox(height: 16),

          // 2. Card "Variation 1 (With Images)"
          Container(
            decoration: BoxDecoration(
              color: _kCardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _kBorder),
            ),
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Variation 1 (With Images)',
                        style: GoogleFonts.inter(
                          color: _kTextPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Text(
                        'Required',
                        style: GoogleFonts.inter(
                          color: const Color(0xFFB45309),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Variation Type Name
                const _FieldLabel(label: 'Variation Type Name', required: true),
                _StyledTextField(
                  controller: widget.typeAName,
                  hint: 'e.g. Color, Style, Model',
                ),
                const SizedBox(height: 16),

                // Image Options
                Text(
                  'Image Options',
                  style: GoogleFonts.inter(
                    color: _kTextPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),

                // List of Image Option Rows
                ...widget.imageOptions.map((opt) {
                  final isNameEmpty = opt.nameCtrl.text.trim().isEmpty;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            // Square image thumbnail
                            SizedBox(
                              width: 48,
                              height: 48,
                              child: opt.localPath != null
                                  ? Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          child: Container(
                                            width: 48,
                                            height: 48,
                                            decoration: BoxDecoration(
                                              border: Border.all(
                                                color: _kBorder,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: _buildThumb(opt.localPath),
                                          ),
                                        ),
                                        if (opt.uploading)
                                          Positioned.fill(
                                            child: Container(
                                              decoration: BoxDecoration(
                                                color: Colors.black38,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              alignment: Alignment.center,
                                              child: const SizedBox(
                                                width: 18,
                                                height: 18,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: _kGold,
                                                    ),
                                              ),
                                            ),
                                          ),
                                        Positioned(
                                          top: -5,
                                          right: -5,
                                          child: GestureDetector(
                                            onTap: () => widget
                                                .onClearImageForOption(opt),
                                            child: Container(
                                              padding: const EdgeInsets.all(2),
                                              decoration: const BoxDecoration(
                                                color: Color(0xFF1E293B),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                Icons.close,
                                                color: Colors.white,
                                                size: 11,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    )
                                  : GestureDetector(
                                      onTap: () =>
                                          widget.onPickImageForOption(opt),
                                      child: CustomPaint(
                                        painter: _DashedRectPainter(
                                          color: _kGold,
                                          radius: 10,
                                          strokeWidth: 1.2,
                                          dash: 4,
                                          gap: 3,
                                        ),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFFFDF5),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              const Icon(
                                                Icons.add,
                                                color: _kGoldDeep,
                                                size: 16,
                                              ),
                                              Text(
                                                'Upload',
                                                style: GoogleFonts.inter(
                                                  color: _kGoldDeep,
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 10),

                            // Option name text field
                            Expanded(
                              child: _StyledTextField(
                                controller: opt.nameCtrl,
                                hint: 'e.g. Black',
                              ),
                            ),
                            const SizedBox(width: 4),

                            // Trash icon button
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: _kTextSecondary,
                                size: 22,
                              ),
                              onPressed: () => widget.onRemoveImageOption(opt),
                            ),
                          ],
                        ),
                        if (isNameEmpty)
                          Padding(
                            padding: const EdgeInsets.only(left: 58, top: 4),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.info_outline_rounded,
                                  color: Color(0xFFD97706),
                                  size: 12,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Name required to generate combinations',
                                  style: GoogleFonts.inter(
                                    color: const Color(0xFFD97706),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  );
                }),

                const SizedBox(height: 4),

                // Dashed gold button: + Add <TypeName> Option (Min 1, max 10)
                if (widget.imageOptions.length < 10)
                  GestureDetector(
                    onTap: widget.onAddImageOption,
                    child: CustomPaint(
                      painter: _DashedRectPainter(
                        color: _kGold,
                        radius: 12,
                        strokeWidth: 1.2,
                        dash: 5,
                        gap: 3,
                      ),
                      child: Container(
                        width: double.infinity,
                        height: 46,
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.add, color: _kGoldDeep, size: 16),
                            const SizedBox(width: 6),
                            Text(
                              addOptLabel,
                              style: GoogleFonts.inter(
                                color: _kGoldDeep,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 3. Card "Variation 2 (Attributes)"
          if (!widget.hasTypeB)
            GestureDetector(
              onTap: widget.onAddVariation2,
              child: CustomPaint(
                painter: _DashedRectPainter(
                  color: _kGold,
                  radius: 16,
                  strokeWidth: 1.2,
                  dash: 5,
                  gap: 3,
                ),
                child: Container(
                  width: double.infinity,
                  height: 48,
                  decoration: BoxDecoration(
                    color: _kCardBg,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.add, color: _kGoldDeep, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        'Add another variation (e.g. Size)',
                        style: GoogleFonts.inter(
                          color: _kGoldDeep,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: _kCardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _kBorder),
              ),
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Variation 2 (Attributes)',
                          style: GoogleFonts.inter(
                            color: _kTextPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: widget.onRemoveVariation2,
                        child: Text(
                          'Remove',
                          style: GoogleFonts.inter(
                            color: _kDanger,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Variation Type Name
                  const _FieldLabel(label: 'Variation Type Name'),
                  _StyledTextField(
                    controller: widget.typeBName,
                    hint: 'e.g. Size, Weight, Capacity',
                  ),
                  const SizedBox(height: 16),

                  // Options
                  Row(
                    children: [
                      Text(
                        'Options',
                        style: GoogleFonts.inter(
                          color: _kTextPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Max 10 options',
                        style: GoogleFonts.inter(
                          color: _kTextMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Box with Chips
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBFBFD),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _kBorder),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ...widget.typeBOptions.map(
                          (item) => Container(
                            padding: const EdgeInsets.only(
                              left: 12,
                              right: 6,
                              top: 6,
                              bottom: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: _kBorder),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  item,
                                  style: GoogleFonts.inter(
                                    color: _kTextPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () => widget.onRemoveTypeBOption(item),
                                  child: const Icon(
                                    Icons.close,
                                    color: _kTextSecondary,
                                    size: 14,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Inline text field or "+ Add <TypeName>" chip
                        if (_isAddingTypeBOption)
                          Container(
                            width: 130,
                            height: 34,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: _kGold, width: 1.5),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _newTypeBOptionCtrl,
                                    autofocus: true,
                                    style: GoogleFonts.inter(
                                      color: _kTextPrimary,
                                      fontSize: 13,
                                    ),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      hintText: 'Value',
                                      hintStyle: GoogleFonts.inter(
                                        color: _kTextMuted,
                                        fontSize: 12,
                                      ),
                                      border: InputBorder.none,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                    onSubmitted: (_) => _submitNewTypeBOption(),
                                  ),
                                ),
                                GestureDetector(
                                  onTap: _submitNewTypeBOption,
                                  child: const Icon(
                                    Icons.check_rounded,
                                    color: _kGoldDeep,
                                    size: 18,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                GestureDetector(
                                  onTap: () {
                                    _newTypeBOptionCtrl.clear();
                                    setState(
                                      () => _isAddingTypeBOption = false,
                                    );
                                  },
                                  child: const Icon(
                                    Icons.close_rounded,
                                    color: _kTextMuted,
                                    size: 16,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (widget.typeBOptions.length < 10)
                          GestureDetector(
                            onTap: () =>
                                setState(() => _isAddingTypeBOption = true),
                            child: CustomPaint(
                              painter: _DashedRectPainter(
                                color: _kGold,
                                radius: 20,
                                strokeWidth: 1.2,
                                dash: 4,
                                gap: 3,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 7,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.add,
                                      color: _kGoldDeep,
                                      size: 14,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      addTypeBChipLabel,
                                      style: GoogleFonts.inter(
                                        color: _kGoldDeep,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

          const SizedBox(height: 20),

          // 4. Section "Stock & Price per Variation"
          Text(
            'Stock & Price per Variation',
            style: GoogleFonts.inter(
              color: _kTextPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _buildSummaryText(),
            style: GoogleFonts.inter(color: _kTextSecondary, fontSize: 12),
          ),

          if (widget.tooManyCombosCount != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                'Too many combinations (${widget.tooManyCombosCount}). Limit is 60.',
                style: GoogleFonts.inter(
                  color: const Color(0xFF92400E),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],

          const SizedBox(height: 14),

          // 5. Highlighted Box "APPLY TO ALL VARIANTS"
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFDF5),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'APPLY TO ALL VARIANTS',
                  style: GoogleFonts.inter(
                    color: const Color(0xFFB45309),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _StyledTextField(
                        controller: _applyPriceCtrl,
                        hint: '0',
                        prefixText: widget.currencyPrefix,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: _StyledTextField(
                        controller: _applyStockCtrl,
                        hint: '0',
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        onPressed: () {
                          widget.onApplyToAll(
                            _applyPriceCtrl.text,
                            _applyStockCtrl.text,
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _kGold,
                          foregroundColor: _kTextPrimary,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                        ),
                        child: Text(
                          'Apply',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // 6. Combination Cards
          ...displayedCombos.map((combo) {
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _kCardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _kBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // 48x48 thumbnail of Variation 1 image option
                      Opacity(
                        opacity: combo.active ? 1.0 : 0.5,
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: combo.imageOption.localPath != null
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: _buildThumb(
                                    combo.imageOption.localPath!,
                                  ),
                                )
                              : Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.image_outlined,
                                    color: _kTextMuted,
                                    size: 22,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Title
                      Expanded(
                        child: Text(
                          combo.label,
                          style: GoogleFonts.inter(
                            color: combo.active
                                ? _kTextPrimary
                                : _kTextSecondary,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ),

                      // Active / Inactive label
                      Text(
                        combo.active ? 'Active' : 'Inactive',
                        style: GoogleFonts.inter(
                          color: _kTextSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(width: 4),

                      // Switch
                      Switch(
                        value: combo.active,
                        onChanged: (v) => widget.onToggleComboActive(combo, v),
                        activeThumbColor: _kGold,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Stock & Price side by side
                  Opacity(
                    opacity: combo.active ? 1.0 : 0.5,
                    child: IgnorePointer(
                      ignoring: !combo.active,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Stock',
                                  style: GoogleFonts.inter(
                                    color: _kTextSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                _StyledTextField(
                                  controller: combo.stockCtrl,
                                  hint: '0',
                                  keyboardType: TextInputType.number,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Price',
                                  style: GoogleFonts.inter(
                                    color: _kTextSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                _StyledTextField(
                                  controller: combo.priceCtrl,
                                  hint: '0',
                                  prefixText: widget.currencyPrefix,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),

          // Expand / Collapse button
          if (widget.combos.length > 5) ...[
            const SizedBox(height: 4),
            Center(
              child: TextButton(
                onPressed: () =>
                    setState(() => _isCombosExpanded = !_isCombosExpanded),
                child: Text(
                  _isCombosExpanded
                      ? 'Show less'
                      : 'View all ${widget.combos.length} combinations',
                  style: GoogleFonts.inter(
                    color: _kGoldDeep,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],

          const SizedBox(height: 16),

          // 7. Card "Default Variation"
          Container(
            decoration: BoxDecoration(
              color: _kCardBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _kBorder),
            ),
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _FieldLabel(label: 'Default Variation'),
                if (activeCombos.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Text(
                      'No active variations available',
                      style: GoogleFonts.inter(
                        color: _kTextMuted,
                        fontSize: 14,
                      ),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value:
                            activeCombos.any(
                              (c) => c.key == widget.defaultComboKey,
                            )
                            ? widget.defaultComboKey
                            : activeCombos.first.key,
                        isExpanded: true,
                        dropdownColor: _kCardBg,
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: _kTextSecondary,
                          size: 20,
                        ),
                        style: GoogleFonts.inter(
                          color: _kTextPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                        onChanged: (val) {
                          if (val != null) widget.onDefaultComboChanged(val);
                        },
                        items: activeCombos
                            .map(
                              (c) => DropdownMenuItem<String>(
                                value: c.key,
                                child: Text(c.label),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 80),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Reusable sub-widgets
// ─────────────────────────────────────────────────────────────────────────────

class _SectionCard extends StatelessWidget {
  
  final String title;
  final String? subtitle;
  final String? subtitleSpan;
  final Widget? trailing;
  final Widget child;

  const _SectionCard({
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  }) : subtitleSpan = null;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _kCardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _kBorder),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 18,
                decoration: BoxDecoration(
                  color: _kGold,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 10),
              
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.inter(
                    color: _kTextPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          if (subtitle != null || subtitleSpan != null) ...[
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: GoogleFonts.inter(
                      color: _kTextSecondary,
                      fontSize: 13,
                    ),
                  ),
                if (subtitleSpan != null)
                  Text(
                    subtitleSpan!,
                    style: GoogleFonts.inter(
                      color: _kGoldDeep,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          child,
        ],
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
          style: GoogleFonts.inter(
            color: _kTextPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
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

  const _StyledTextField({
    required this.controller,
    required this.hint,
    this.maxLines = 1,
    this.keyboardType,
    this.prefixText,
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
        prefixStyle: GoogleFonts.inter(
          color: _kGoldDeep,
          fontWeight: FontWeight.w600,
        ),
        suffixStyle: GoogleFonts.inter(color: _kTextSecondary, fontSize: 13),
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: _kGold, width: 1.5),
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

  const _StyledDropdown({
    required this.hint,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          hint: Text(
            hint,
            style: GoogleFonts.inter(color: _kTextMuted, fontSize: 14),
          ),
          dropdownColor: Colors.white,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: _kTextSecondary,
          ),
          isExpanded: true,
          style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 14),
          onChanged: onChanged,
          items: items
              .map((c) => DropdownMenuItem(value: c, child: Text(c)))
              .toList(),
        ),
      ),
    );
  }
}

class _KeywordsField extends StatelessWidget {
  final List<String> keywords;
  final TextEditingController controller;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;

  const _KeywordsField({
    required this.keywords,
    required this.controller,
    required this.onAdd,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ...keywords.map(
            (kw) => _Chip(label: kw, onRemove: () => onRemove(kw)),
          ),
          SizedBox(
            width: 130,
            child: TextField(
              controller: controller,
              style: GoogleFonts.inter(color: _kTextPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Add keyword...',
                hintStyle: GoogleFonts.inter(color: _kTextMuted, fontSize: 13),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
              ),
              onSubmitted: onAdd,
              textInputAction: TextInputAction.done,
            ),
          ),
        ],
      ),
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
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E7),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              color: const Color(0xFFB45309),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 5),
          GestureDetector(
            onTap: onRemove,
            child: const Icon(
              Icons.close_rounded,
              color: Color(0xFFB45309),
              size: 14,
            ),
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

  _DashedBorderPainter({
    required this.color,
    this.strokeWidth = 1.5,
    this.dash = 6,
    this.gap = 4,
    this.radius = 16,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        strokeWidth / 2,
        strokeWidth / 2,
        size.width - strokeWidth,
        size.height - strokeWidth,
      ),
      Radius.circular(radius),
    );

    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics();

    for (final metric in metrics) {
      double distance = 0.0;
      while (distance < metric.length) {
        final double len = (distance + dash < metric.length)
            ? dash
            : metric.length - distance;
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

class _ImageSlot extends StatelessWidget {
  final int index;
  final bool isCover;
  final dynamic imagePath;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  const _ImageSlot({
    required this.index,
    required this.isCover,
    required this.imagePath,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final bool isFilled = imagePath != null;

    ImageProvider? getImageProvider() {
      if (!isFilled) return null;
      if (imagePath is Uint8List) return MemoryImage(imagePath as Uint8List);
      if (kIsWeb || _isRemote(imagePath)) return NetworkImage(imagePath as String);
      return FileImage(File(imagePath as String));
    }

    Widget content;

    if (isFilled) {
      content = Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          image: DecorationImage(image: getImageProvider()!, fit: BoxFit.cover),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Stack(
          children: [
            if (isCover)
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _kGold,
                    borderRadius: BorderRadius.circular(5),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                  child: Text(
                    'COVER',
                    style: GoogleFonts.inter(
                      color: Colors.black,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            if (onRemove != null)
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  onTap: onRemove,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 14,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    } else {
      final Color borderColor = isCover ? _kGold : const Color(0xFFCBD5E1);
      final Color circleColor = isCover
          ? const Color(0xFFFFF9E6)
          : const Color(0xFFF1F5F9);
      final Color iconColor = isCover
          ? const Color(0xFFD97706)
          : const Color(0xFF94A3B8);

      content = CustomPaint(
        painter: _DashedBorderPainter(
          color: borderColor,
          strokeWidth: 1.5,
          dash: 6,
          gap: 4,
          radius: 16,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: isCover ? const Color(0xFFFCFDFE) : Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Stack(
            children: [
              if (isCover)
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: _kGold,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      'COVER',
                      style: GoogleFonts.inter(
                        color: Colors.black,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: circleColor,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.add_rounded,
                          color: iconColor,
                          size: 22,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: isCover ? 14 : 13,
                          fontWeight: isCover
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: isCover
                              ? _kTextPrimary
                              : const Color(0xFF475569),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle!,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w400,
                            color: _kTextMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: content,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Publish Success Sheet
// ─────────────────────────────────────────────────────────────────────────────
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
            style: GoogleFonts.inter(
              color: _kTextPrimary,
              fontWeight: FontWeight.w800,
              fontSize: 22,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'It is now active and visible to buyers. You can edit it or make it inactive any time from My Products.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              color: _kTextSecondary,
              fontSize: 14,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 28),
          ElevatedButton(
            onPressed: onDone,
            style: ElevatedButton.styleFrom(
              backgroundColor: _kGold,
              foregroundColor: Colors.black,
              minimumSize: const Size(double.infinity, 52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Text(
              'Back to My Products',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
