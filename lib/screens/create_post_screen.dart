import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:meet_my_app_seller/models/post.dart';
import 'package:meet_my_app_seller/models/product_summary.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/services/post_service.dart';
import 'package:meet_my_app_seller/services/upload_service.dart';
import 'package:meet_my_app_seller/widgets/post/tag_product_bottom_sheet.dart';
import 'package:provider/provider.dart';

const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kMuted = Color(0xFF94A3B8);
const _kYellow = Color(0xFFFADB2A);
const _kBorder = Color(0xFFE5E7EB);

/// Write a new post, or edit [post]. Pops with the saved [Post].
class CreatePostScreen extends StatefulWidget {
  final Post? post;

  const CreatePostScreen({super.key, this.post});

  @override
  State<CreatePostScreen> createState() => _CreatePostScreenState();
}

/// A photo slot: either uploading, or uploaded with its URL.
class _Photo {
  String? url;
  bool get uploading => url == null;
}

class _CreatePostScreenState extends State<CreatePostScreen> {
  static const int _maxPhotos = 6;
  static const int _maxProducts = 5;
  static const int _maxLength = 3000;

  final PostService _postService = PostService();
  final UploadService _uploadService = UploadService();
  final ImagePicker _picker = ImagePicker();
  late final TextEditingController _textCtrl;

  final List<_Photo> _photos = [];
  late List<ProductSummary> _products;
  bool _saving = false;

  bool get _isEditing => widget.post != null;
  bool get _uploading => _photos.any((p) => p.uploading);
  bool get _canSubmit =>
      !_saving && !_uploading && (_textCtrl.text.trim().isNotEmpty || _photos.isNotEmpty);

  @override
  void initState() {
    super.initState();
    final post = widget.post;
    _textCtrl = TextEditingController(text: post?.body ?? '')..addListener(() => setState(() {}));
    _products = [...?post?.products];
    for (final url in post?.imageUrls ?? const <String>[]) {
      _photos.add(_Photo()..url = url);
    }
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _addPhotos() async {
    final room = _maxPhotos - _photos.length;
    if (room <= 0) return;
    final picked = await _picker.pickMultiImage(
      imageQuality: 85,
      maxWidth: 1600,
      limit: room > 1 ? room : null, // the picker requires limit >= 2
    );
    if (picked.isEmpty || !mounted) return;
    for (final file in picked.take(room)) {
      final photo = _Photo();
      setState(() => _photos.add(photo));
      _upload(photo, file);
    }
  }

  Future<void> _upload(_Photo photo, XFile file) async {
    try {
      final url = await _uploadService.uploadImage(file);
      if (!mounted) return;
      setState(() => photo.url = url);
    } catch (e) {
      if (!mounted) return;
      setState(() => _photos.remove(photo));
      _snack('Upload failed: $e');
    }
  }

  Future<void> _tagProducts() async {
    final result = await showTagProductsSheet(context, selected: _products, max: _maxProducts);
    if (result != null && mounted) setState(() => _products = result);
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final body = _textCtrl.text.trim();
    final imageUrls = [for (final p in _photos) p.url!];
    final productIds = [for (final p in _products) p.id];
    try {
      final saved = _isEditing
          ? await _postService.updatePost(widget.post!.id,
              body: body, imageUrls: imageUrls, productIds: productIds)
          : await _postService.createPost(body: body, imageUrls: imageUrls, productIds: productIds);
      if (!mounted) return;
      _snack(_isEditing ? 'Post updated' : 'Posted');
      Navigator.pop(context, saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack('Could not ${_isEditing ? 'save' : 'post'}: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final seller = context.watch<AuthProvider>().seller;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: _kYellow,
        surfaceTintColor: Colors.transparent,
        foregroundColor: _kNavy,
        centerTitle: true,
        title: Text(
          _isEditing ? 'Edit post' : 'New post',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
        ),
      ),
      bottomNavigationBar: _buildPostBar(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: _kYellow,
                foregroundImage: seller?.logoUrl == null ? null : NetworkImage(seller!.logoUrl!),
                child: Text(seller?.initials ?? '?',
                    style: const TextStyle(color: _kNavy, fontWeight: FontWeight.w800, fontSize: 16)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  seller?.displayName ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: _kNavy),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _textCtrl,
            enabled: !_saving,
            autofocus: !_isEditing,
            minLines: 5,
            maxLines: null,
            maxLength: _maxLength,
            textCapitalization: TextCapitalization.sentences,
            style: const TextStyle(fontSize: 17, height: 1.45, color: _kNavy),
            decoration: const InputDecoration(
              hintText: 'Share an update: new stock, a product launch, a bulk offer…',
              hintStyle: TextStyle(color: _kMuted, fontSize: 17),
              border: InputBorder.none,
              counterStyle: TextStyle(color: _kSlate, fontSize: 13),
            ),
          ),
          if (_photos.isNotEmpty) ...[
            const SizedBox(height: 8),
            _buildPhotoGrid(),
          ],
          if (_products.isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildTaggedProducts(),
          ],
          const SizedBox(height: 16),
          const Divider(height: 1, color: _kBorder),
          const SizedBox(height: 6),
          _ActionRow(
            icon: Icons.image_outlined,
            label: 'Add photos',
            count: '${_photos.length}/$_maxPhotos',
            onTap: !_saving && _photos.length < _maxPhotos ? _addPhotos : null,
          ),
          _ActionRow(
            icon: Icons.sell_outlined,
            label: 'Tag products',
            count: '${_products.length}/$_maxProducts',
            onTap: _saving ? null : _tagProducts,
          ),
        ],
      ),
    );
  }

  /// Full-width yellow Post / Save button above the system bar.
  Widget _buildPostBar() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: _kBorder)),
      ),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.of(context).padding.bottom),
      child: SizedBox(
        height: 54,
        child: ElevatedButton(
          onPressed: _canSubmit ? _submit : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: _kYellow,
            foregroundColor: _kNavy,
            disabledBackgroundColor: _kYellow.withValues(alpha: 0.45),
            disabledForegroundColor: _kNavy.withValues(alpha: 0.5),
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          child: _saving
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2, color: _kNavy),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(_isEditing ? Icons.check_rounded : Icons.send_outlined, size: 22),
                    const SizedBox(width: 10),
                    Text(
                      _isEditing ? 'Save' : 'Post',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildPhotoGrid() {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        for (final photo in _photos)
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (photo.uploading)
                  const ColoredBox(
                    color: Color(0xFFF1F5F9),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2, color: _kNavy),
                      ),
                    ),
                  )
                else
                  Image.network(photo.url!, fit: BoxFit.cover),
                if (!photo.uploading && !_saving)
                  Positioned(
                    top: 2,
                    right: 2,
                    child: IconButton(
                      tooltip: 'Remove photo',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _photos.remove(photo)),
                      icon: const Icon(
                        Icons.close,
                        size: 20,
                        color: Colors.white,
                        shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildTaggedProducts() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Tagged products', style: TextStyle(fontWeight: FontWeight.w700, color: _kNavy)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in _products)
              InputChip(
                label: Text(p.name, overflow: TextOverflow.ellipsis),
                onDeleted: _saving ? null : () => setState(() => _products.removeWhere((x) => x.id == p.id)),
                backgroundColor: const Color(0xFFF8FAFC),
                side: const BorderSide(color: _kBorder),
              ),
          ],
        ),
      ],
    );
  }
}

/// "Add photos 1/6" style row.
class _ActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String count;
  final VoidCallback? onTap;

  const _ActionRow({required this.icon, required this.label, required this.count, this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 26, color: enabled ? _kNavy : _kMuted),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: enabled ? _kNavy : _kMuted),
              ),
            ),
            Text(count, style: const TextStyle(color: _kSlate, fontSize: 14)),
          ],
        ),
      ),
    );
  }
}
