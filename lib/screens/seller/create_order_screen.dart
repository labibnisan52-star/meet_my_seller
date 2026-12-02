import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:provider/provider.dart';
import 'package:meet_my_app_seller/models/product_detail_model.dart';
import 'package:meet_my_app_seller/models/product_summary.dart';
import 'package:meet_my_app_seller/models/seller_order.dart';
import 'package:meet_my_app_seller/services/order_service.dart';
import 'package:meet_my_app_seller/services/product_service.dart';

const _kBg = Color(0xFFF5F6FA);
const _kYellow = Color(0xFFFADB2A);
const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kMuted = Color(0xFF94A3B8);
const _kBorder = Color(0xFFE5E7EB);
const _kDanger = Color(0xFFDC2626);

/// One product line being added to the order.
class _Line {
  final ProductDetailModel product;
  final ProductVariantModel? variant;
  int quantity;

  _Line({required this.product, this.variant, required this.quantity});

  String get key => '${product.id}|${variant?.id ?? ''}';

  /// Same rule as the backend: the tier reached by the product's combined
  /// quantity ([productQty], all its variations together); a variant's own
  /// price only when the product has no tiers.
  double? unitPriceFor(int productQty) {
    final tiers = [...product.priceTiers]..sort((a, b) => a.minQty.compareTo(b.minQty));
    if (tiers.isEmpty) return variant?.price;
    final reached = tiers.where((t) => productQty >= t.minQty).toList();
    return (reached.isEmpty ? tiers.first : reached.last).price;
  }

  double lineTotalFor(int productQty) => (unitPriceFor(productQty) ?? 0) * quantity;

  String? get variantLabel => variant?.labelForTypes(product.variationTypes);
}

/// Records a deal agreed by phone or WhatsApp. The order starts accepted
/// straight away. Pops with the created [SellerOrder].
class CreateOrderScreen extends StatefulWidget {
  const CreateOrderScreen({super.key});

  @override
  State<CreateOrderScreen> createState() => _CreateOrderScreenState();
}

class _CreateOrderScreenState extends State<CreateOrderScreen> {
  final _formKey = GlobalKey<FormState>();
  final _orderService = OrderService();
  final _productService = ProductService();

  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _companyCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _deliveryCtrl = TextEditingController();
  final _discountCtrl = TextEditingController();
  final _buyerNoteCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  final List<_Line> _lines = [];
  DateTime? _shipBy;
  bool _saving = false;
  bool _addingProduct = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Settings → Default delivery charge.
    final d = context.read<AuthProvider>().seller?.defaultDeliveryCharge;
    if (d != null && d > 0) _deliveryCtrl.text = d % 1 == 0 ? '${d.toInt()}' : '$d';
    for (final c in [_deliveryCtrl, _discountCtrl]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl, _phoneCtrl, _companyCtrl, _addressCtrl,
      _deliveryCtrl, _discountCtrl, _buyerNoteCtrl, _notesCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _currency => _lines.isEmpty ? 'BDT' : _lines.first.product.currency;
  /// A product's variations count together (minimum order, price tier).
  int _productQty(String productId, {_Line? except}) => _lines
      .where((l) => l.product.id == productId && !identical(l, except))
      .fold(0, (n, l) => n + l.quantity);

  double get _subtotal => _lines.fold(0, (s, l) => s + l.lineTotalFor(_productQty(l.product.id)));
  double get _delivery => double.tryParse(_deliveryCtrl.text.trim()) ?? 0;
  double get _discount => double.tryParse(_discountCtrl.text.trim()) ?? 0;
  double get _total => _subtotal + _delivery - _discount;
  String _money(num v) => formatMoney(v, _currency);

  // ── Adding products ───────────────────────────────────────────────────────

  Future<void> _addProduct() async {
    final picked = await showModalBottomSheet<ProductSummary>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => const _ProductPickerSheet(),
    );
    if (picked == null || !mounted) return;

    setState(() => _addingProduct = true);
    ProductDetailModel detail;
    try {
      detail = await _productService.fetchProductDetail(picked.id);
    } catch (e) {
      if (mounted) {
        setState(() => _addingProduct = false);
        _snack('Could not load product: $e');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _addingProduct = false);

    if (_lines.isNotEmpty && detail.currency != _currency) {
      _snack('All products in one order must use the same currency ($_currency).');
      return;
    }
    if (detail.variants.isEmpty && detail.priceTiers.isEmpty) {
      _snack('"${detail.name}" has no price set. Edit the product first.');
      return;
    }

    final line = await showDialog<_Line>(
      context: context,
      builder: (_) => _LineDialog(product: detail, otherQty: _productQty(detail.id)),
    );
    if (line == null || !mounted) return;
    setState(() {
      final existing = _lines.where((l) => l.key == line.key).firstOrNull;
      if (existing != null) {
        existing.quantity += line.quantity;
      } else {
        _lines.add(line);
      }
    });
  }

  Future<void> _editLine(_Line line) async {
    final updated = await showDialog<_Line>(
      context: context,
      builder: (_) => _LineDialog(
        product: line.product,
        initial: line,
        otherQty: _productQty(line.product.id, except: line),
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        final i = _lines.indexOf(line);
        _lines[i] = updated;
      });
    }
  }

  // ── Submit ────────────────────────────────────────────────────────────────

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    final formOk = _formKey.currentState!.validate();
    if (_lines.isEmpty) {
      setState(() => _error = 'Add at least one product.');
      return;
    }
    if (!formOk) return;
    for (final l in _lines) {
      final total = _productQty(l.product.id);
      if (total < l.product.moq) {
        setState(() => _error = 'Minimum order for "${l.product.name}" is ${l.product.moq} '
            '${l.product.shortUnit}${l.product.variants.isEmpty ? '' : ' for all variations together'} '
            '(now $total).');
        return;
      }
    }
    if (_total < 0) {
      setState(() => _error = "Discount can't be more than the order amount.");
      return;
    }
    FocusScope.of(context).unfocus();

    setState(() => _saving = true);
    try {
      String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
      final order = await _orderService.createManualOrder(
        buyerName: _nameCtrl.text.trim(),
        buyerPhone: _phoneCtrl.text.trim(),
        buyerCompany: opt(_companyCtrl),
        buyerAddress: _addressCtrl.text.trim(),
        items: [
          for (final l in _lines)
            NewOrderItem(productId: l.product.id, variantId: l.variant?.id, quantity: l.quantity),
        ],
        deliveryCharge: _delivery,
        discount: _discount,
        shipBy: _shipBy,
        buyerNote: opt(_buyerNoteCtrl),
        sellerNotes: opt(_notesCtrl),
      );
      if (!mounted) return;
      _snack('Order ${order.orderNumber} created');
      Navigator.pop(context, order);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kYellow,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _kNavy,
        title: const Text('New order', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              const Text(
                'Record a deal agreed by phone or WhatsApp. The order is accepted '
                'straight away.',
                style: TextStyle(color: _kSlate, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 16),
              _Card(
                title: 'Buyer',
                child: Column(
                  children: [
                    _field(_nameCtrl, 'Buyer name', required: true, maxLength: 120,
                        caps: TextCapitalization.words),
                    _field(_phoneCtrl, 'Phone', required: true, maxLength: 30, keyboard: TextInputType.phone),
                    _field(_companyCtrl, 'Company (optional)', maxLength: 120, caps: TextCapitalization.words),
                    _field(_addressCtrl, 'Delivery address', required: true, maxLength: 300, maxLines: 3,
                        caps: TextCapitalization.sentences),
                  ],
                ),
              ),
              _Card(
                title: 'Products',
                trailing: _addingProduct
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : TextButton.icon(
                        onPressed: _saving ? null : _addProduct,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add product'),
                      ),
                child: _lines.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('No products added yet.', style: TextStyle(color: _kMuted)),
                      )
                    : Column(
                        children: [
                          for (final line in _lines)
                            _LineTile(
                              productQty: _productQty(line.product.id),
                              line: line,
                              money: _money,
                              onEdit: _saving ? null : () => _editLine(line),
                              onRemove: _saving ? null : () => setState(() => _lines.remove(line)),
                            ),
                        ],
                      ),
              ),
              _Card(
                title: 'Delivery & payment',
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: _moneyField(_deliveryCtrl, 'Delivery charge')),
                        const SizedBox(width: 12),
                        Expanded(child: _moneyField(_discountCtrl, 'Discount')),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Text('Ship by', style: TextStyle(color: _kSlate)),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: _saving ? null : _pickShipBy,
                          icon: const Icon(Icons.event_outlined, size: 18),
                          label: Text(_shipBy == null ? 'Optional' : DateFormat('d MMM yyyy').format(_shipBy!)),
                        ),
                        if (_shipBy != null)
                          IconButton(
                            tooltip: 'Clear date',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setState(() => _shipBy = null),
                          ),
                      ],
                    ),
                    const Divider(),
                    _summaryRow('Subtotal', _money(_subtotal)),
                    _summaryRow('Delivery charge', _money(_delivery)),
                    if (_discount > 0) _summaryRow('Discount', '− ${_money(_discount)}'),
                    _summaryRow('Total', _money(_total < 0 ? 0 : _total), bold: true),
                  ],
                ),
              ),
              _Card(
                title: 'Notes',
                child: Column(
                  children: [
                    _field(_buyerNoteCtrl, "Buyer's request (optional)", maxLength: 1000, maxLines: 3,
                        caps: TextCapitalization.sentences),
                    _field(_notesCtrl, 'Private notes (optional, only you see these)', maxLength: 2000,
                        maxLines: 3, caps: TextCapitalization.sentences),
                  ],
                ),
              ),
              if (_error != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(10)),
                  child: Text(_error!, style: const TextStyle(color: _kDanger, fontWeight: FontWeight.w500)),
                ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: _kBorder))),
          child: FilledButton(
            onPressed: _saving ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: _kYellow,
              foregroundColor: _kNavy,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: _saving
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: _kNavy))
                : Text(
                    _lines.isEmpty ? 'Create order' : 'Create order · ${_money(_total < 0 ? 0 : _total)}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickShipBy() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _shipBy ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _shipBy = picked);
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    bool required = false,
    int? maxLength,
    int maxLines = 1,
    TextInputType? keyboard,
    TextCapitalization caps = TextCapitalization.none,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextFormField(
        controller: ctrl,
        enabled: !_saving,
        maxLength: maxLength,
        maxLines: maxLines,
        minLines: 1,
        keyboardType: keyboard,
        textCapitalization: caps,
        decoration: InputDecoration(labelText: label, counterText: '', isDense: true),
        validator: required ? (v) => (v?.trim().isEmpty ?? true) ? 'Required' : null : null,
      ),
    );
  }

  Widget _moneyField(TextEditingController ctrl, String label) {
    return TextFormField(
      controller: ctrl,
      enabled: !_saving,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        hintText: '0',
        prefixText: '${currencySymbol(_currency)} ',
        isDense: true,
      ),
      validator: (v) {
        final t = v?.trim() ?? '';
        if (t.isEmpty) return null;
        final n = double.tryParse(t);
        if (n == null || n < 0) return 'Enter 0 or more';
        if (RegExp(r'\.\d{3,}$').hasMatch(t)) return 'Max 2 decimals';
        return null;
      },
    );
  }

  Widget _summaryRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Text(label, style: TextStyle(color: bold ? _kNavy : _kSlate, fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
          const Spacer(),
          Text(value, style: TextStyle(color: _kNavy, fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
              fontSize: bold ? 16 : 14)),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Widget child;

  const _Card({required this.title, this.trailing, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 36,
            child: Row(
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: _kNavy)),
                const Spacer(),
                ?trailing,
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _LineTile extends StatelessWidget {
  final _Line line;
  final String Function(num) money;
  final VoidCallback? onEdit;
  final VoidCallback? onRemove;

  /// All variations of this product together.
  final int productQty;

  const _LineTile({required this.line, required this.productQty, required this.money, this.onEdit, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final price = line.unitPriceFor(productQty);
    final cover = line.variant?.imageUrl ?? (line.product.imageUrls.isEmpty ? null : line.product.imageUrls.first);
    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 44,
                height: 44,
                child: cover == null
                    ? const ColoredBox(color: Color(0xFFF1F5F9))
                    : Image.network(cover, fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFF1F5F9))),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy, fontSize: 13.5)),
                  if (line.variantLabel != null)
                    Text(line.variantLabel!, style: const TextStyle(color: _kSlate, fontSize: 12)),
                  Text(
                    '${line.quantity} ${line.product.shortUnit} × ${price == null ? '—' : money(price)}',
                    style: const TextStyle(color: _kSlate, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            Text(money(line.lineTotalFor(productQty)), style: const TextStyle(fontWeight: FontWeight.w800, color: _kNavy)),
            IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.close, size: 18, color: _kMuted),
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

/// Choose a variation (if any) and quantity for one product.
class _LineDialog extends StatefulWidget {
  final ProductDetailModel product;
  final _Line? initial;

  /// Quantity of this product already on other lines (other variations).
  final int otherQty;

  const _LineDialog({required this.product, this.initial, this.otherQty = 0});

  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  late ProductVariantModel? _variant = widget.initial?.variant ??
      (widget.product.variants.isEmpty
          ? null
          : widget.product.variants.firstWhere((v) => v.isDefault, orElse: () => widget.product.variants.first));
  late final TextEditingController _qtyCtrl =
      TextEditingController(text: '${widget.initial?.quantity ?? widget.product.moq}');
  String? _error;

  ProductDetailModel get p => widget.product;
  int? get _qty => int.tryParse(_qtyCtrl.text.trim());

  @override
  void dispose() {
    _qtyCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    final qty = _qty;
    if (qty == null || qty < 1) {
      setState(() => _error = 'Enter a quantity');
      return;
    }
    // Products without variations: one line, so it must reach the minimum.
    // With variations the minimum is for all of them together, checked when
    // the order is created.
    if (p.variants.isEmpty && qty < p.moq) {
      setState(() => _error = 'Minimum order is ${p.moq} ${p.shortUnit}');
      return;
    }
    if (p.variants.isNotEmpty && _variant == null) {
      setState(() => _error = 'Choose a variation');
      return;
    }
    Navigator.pop(context, _Line(product: p, variant: _variant, quantity: qty));
  }

  @override
  Widget build(BuildContext context) {
    final preview = _Line(product: p, variant: _variant, quantity: _qty ?? 0);
    final combined = widget.otherQty + (_qty ?? 0);
    final price = preview.unitPriceFor(combined);
    final stock = _variant?.stock ?? p.stock;
    return AlertDialog(
      title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (p.variants.isNotEmpty) ...[
              const Text('Variation', style: TextStyle(fontWeight: FontWeight.w700, color: _kNavy)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final v in p.variants)
                    ChoiceChip(
                      label: Text(v.labelForTypes(p.variationTypes)),
                      selected: _variant?.id == v.id,
                      onSelected: (_) => setState(() => _variant = v),
                      selectedColor: _kYellow,
                      showCheckmark: false,
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _qtyCtrl,
              keyboardType: TextInputType.number,
              autofocus: p.variants.isEmpty,
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(
                labelText: 'Quantity (${p.shortUnit})',
                helperText: p.variants.isEmpty
                    ? 'Minimum ${p.moq}${stock == null ? '' : ' · $stock in stock'}'
                    : 'Minimum ${p.moq} for all variations together'
                        '${widget.otherQty > 0 ? ' · ${widget.otherQty} on other lines' : ''}',
                errorText: _error,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              price == null
                  ? 'No price set'
                  : '${p.formatAmount(price)} each · ${p.formatAmount(preview.lineTotalFor(combined))} total',
              style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _kYellow, foregroundColor: _kNavy),
          onPressed: _confirm,
          child: Text(widget.initial == null ? 'Add' : 'Update'),
        ),
      ],
    );
  }
}

/// Lists the seller's products to add to an order.
class _ProductPickerSheet extends StatefulWidget {
  const _ProductPickerSheet();

  @override
  State<_ProductPickerSheet> createState() => _ProductPickerSheetState();
}

class _ProductPickerSheetState extends State<_ProductPickerSheet> {
  final ProductService _service = ProductService();
  List<ProductSummary> _products = [];
  bool _loading = true;
  String? _error;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _service.fetchAllMyProducts();
      if (mounted) setState(() => _products = list);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final visible = q.isEmpty ? _products : _products.where((p) => p.name.toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Add product', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _kNavy)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search your products',
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
                filled: true,
                fillColor: const Color(0xFFF1F5F9),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: _kYellow))
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: _kSlate)),
                            TextButton(onPressed: _load, child: const Text('Try again')),
                          ],
                        ),
                      )
                    : _products.isEmpty
                        ? const Center(child: Text('Add products first.', style: TextStyle(color: _kSlate)))
                        : ListView.builder(
                            itemCount: visible.length,
                            itemBuilder: (_, i) {
                              final p = visible[i];
                              return ListTile(
                                onTap: () => Navigator.pop(context, p),
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: p.coverUrl == null
                                        ? const ColoredBox(color: Color(0xFFF1F5F9))
                                        : Image.network(p.coverUrl!, fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) => const ColoredBox(color: Color(0xFFF1F5F9))),
                                  ),
                                ),
                                title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  [
                                    p.priceRangeText,
                                    'MOQ ${p.moq}',
                                    if (p.totalStock != null) '${p.totalStock} in stock',
                                    if (!p.isActive) 'Inactive',
                                  ].join(' · '),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
