import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/core/bd_districts.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/providers/category_provider.dart';
import 'package:meet_my_app_seller/services/upload_service.dart';
import 'package:meet_my_app_seller/theme/app_theme.dart';
import 'package:meet_my_app_seller/widgets/auth/auth_scaffold.dart';
import 'package:provider/provider.dart';

/// Edit the seller's store: branding (logo, cover), required business
/// details, and optional "about" information shown on the store page.
class EditStoreScreen extends StatefulWidget {
  const EditStoreScreen({super.key});

  @override
  State<EditStoreScreen> createState() => _EditStoreScreenState();
}

class _EditStoreScreenState extends State<EditStoreScreen> {
  static const List<String> _businessTypes = [
    'Manufacturer',
    'Wholesaler',
    'Distributor',
    'Trading Company',
    'Importer',
    'Exporter',
  ];
  static const int _maxCategories = 5;
  static final RegExp _bdMobile = RegExp(r'^(?:\+?880|0)?(1[3-9]\d{8})$');

  final _formKey = GlobalKey<FormState>();
  final _uploadService = UploadService();
  final _picker = ImagePicker();

  late final TextEditingController _companyCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _aboutCtrl;
  late final TextEditingController _yearCtrl;
  String? _businessType;
  String? _district;
  late final List<String> _categories;

  String? _logoUrl;
  String? _coverUrl;
  bool _uploadingLogo = false;
  bool _uploadingCover = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    final s = context.read<AuthProvider>().seller;
    _companyCtrl = TextEditingController(text: s?.companyName ?? '');
    _nameCtrl = TextEditingController(text: s?.contactName ?? '');
    _phoneCtrl = TextEditingController(text: s?.phone ?? '');
    _addressCtrl = TextEditingController(text: s?.address ?? '');
    _aboutCtrl = TextEditingController(text: s?.about ?? '');
    _yearCtrl = TextEditingController(text: s?.yearEstablished?.toString() ?? '');
    _businessType = _businessTypes.contains(s?.businessType) ? s?.businessType : null;
    _district = bdDistrictNames.contains(s?.district) ? s?.district : null;
    _categories = [...?s?.mainCategories];
    _logoUrl = s?.logoUrl;
    _coverUrl = s?.coverUrl;
  }

  @override
  void dispose() {
    for (final c in [_companyCtrl, _nameCtrl, _phoneCtrl, _addressCtrl, _aboutCtrl, _yearCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _isFirstTime => !(context.read<AuthProvider>().seller?.profileComplete ?? false);
  bool get _uploading => _uploadingLogo || _uploadingCover;

  /// Category choices: the app's list plus anything already selected.
  List<String> get _categoryChoices {
    final all = [...context.read<CategoryProvider>().categories];
    for (final c in _categories) {
      if (!all.any((x) => x.toLowerCase() == c.toLowerCase())) all.add(c);
    }
    return all;
  }

  Future<void> _pickImage({required bool isLogo}) async {
    final image = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: isLogo ? 800 : 1600,
    );
    if (image == null || !mounted) return;
    setState(() => isLogo ? _uploadingLogo = true : _uploadingCover = true);
    try {
      final url = await _uploadService.uploadImage(image);
      if (!mounted) return;
      setState(() => isLogo ? _logoUrl = url : _coverUrl = url);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Upload failed: $e')));
    } finally {
      if (mounted) setState(() => isLogo ? _uploadingLogo = false : _uploadingCover = false);
    }
  }

  /// Stores numbers in one format: +8801XXXXXXXXX.
  static String _normalisePhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[\s-]'), '');
    final match = _bdMobile.firstMatch(digits);
    return match == null ? digits : '+880${match.group(1)}';
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (_uploading) {
      setState(() => _error = 'Please wait for the image upload to finish.');
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    final wasFirstTime = _isFirstTime;
    final yearText = _yearCtrl.text.trim();
    final error = await context.read<AuthProvider>().updateSeller({
      'company_name': _companyCtrl.text.trim(),
      'contact_name': _nameCtrl.text.trim(),
      'phone': _normalisePhone(_phoneCtrl.text),
      'business_type': _businessType,
      'address': _addressCtrl.text.trim(),
      'district': _district,
      'about': _aboutCtrl.text.trim(),
      'year_established': yearText.isEmpty ? null : int.parse(yearText),
      'main_categories': _categories,
      'logo_url': _logoUrl ?? '',
      'cover_url': _coverUrl ?? '',
    });
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(wasFirstTime ? 'Profile completed. Your store is ready.' : 'Store profile updated.'),
      behavior: SnackBarBehavior.floating,
    ));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final busy = auth.isBusy;

    return Scaffold(
      backgroundColor: AppTheme.authPageBg,
      appBar: AppBar(
        backgroundColor: AppTheme.authYellow,
        surfaceTintColor: Colors.transparent,
        title: Text(
          _isFirstTime ? 'Complete Your Profile' : 'Edit Store Profile',
          style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            if (_error != null) AuthErrorBanner(_error!),
            _Section(
              title: 'Store branding',
              subtitle: 'Your logo and cover photo appear at the top of your store page.',
              child: _BrandingEditor(
                logoUrl: _logoUrl,
                coverUrl: _coverUrl,
                uploadingLogo: _uploadingLogo,
                uploadingCover: _uploadingCover,
                enabled: !busy,
                onPickLogo: () => _pickImage(isLogo: true),
                onPickCover: () => _pickImage(isLogo: false),
                onRemoveLogo: () => setState(() => _logoUrl = null),
                onRemoveCover: () => setState(() => _coverUrl = null),
              ),
            ),
            const SizedBox(height: 16),
            Form(
              key: _formKey,
              child: Column(
                children: [
                  _Section(
                    title: 'Business details',
                    subtitle: 'Required. Buyers use these to trust and contact you.',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ReadOnlyEmail(email: auth.email ?? ''),
                        AuthTextField(
                          controller: _companyCtrl,
                          label: 'Company / Store Name',
                          hint: 'e.g. TechCorp BD',
                          icon: Icons.storefront_outlined,
                          enabled: !busy,
                          textCapitalization: TextCapitalization.words,
                          autofillHints: const [AutofillHints.organizationName],
                          validator: (v) {
                            final t = v?.trim() ?? '';
                            if (t.isEmpty) return 'Enter your company or store name';
                            if (t.length > 120) return 'Keep it under 120 characters';
                            return null;
                          },
                        ),
                        AuthTextField(
                          controller: _nameCtrl,
                          label: 'Contact Person',
                          hint: 'e.g. Rahim Uddin',
                          icon: Icons.person_outline_rounded,
                          enabled: !busy,
                          textCapitalization: TextCapitalization.words,
                          autofillHints: const [AutofillHints.name],
                          validator: AuthValidators.required("Enter the contact person's name"),
                        ),
                        AuthTextField(
                          controller: _phoneCtrl,
                          label: 'Mobile Number',
                          hint: '01XXXXXXXXX',
                          icon: Icons.phone_outlined,
                          enabled: !busy,
                          keyboardType: TextInputType.phone,
                          autofillHints: const [AutofillHints.telephoneNumber],
                          validator: (v) {
                            final t = (v ?? '').replaceAll(RegExp(r'[\s-]'), '');
                            if (t.isEmpty) return 'Enter a mobile number';
                            if (!_bdMobile.hasMatch(t)) return 'Enter a valid Bangladeshi mobile number';
                            return null;
                          },
                        ),
                        _DropdownField(
                          label: 'Business Type',
                          hint: 'Select type',
                          icon: Icons.business_center_outlined,
                          requiredMessage: 'Select your business type',
                          value: _businessType,
                          options: _businessTypes,
                          enabled: !busy,
                          onChanged: (v) => setState(() => _businessType = v),
                        ),
                        AuthTextField(
                          controller: _addressCtrl,
                          label: 'Business Address',
                          hint: 'e.g. House 12, Road 5, Tejgaon, Dhaka',
                          icon: Icons.location_on_outlined,
                          enabled: !busy,
                          textCapitalization: TextCapitalization.sentences,
                          autofillHints: const [AutofillHints.fullStreetAddress],
                          validator: (v) {
                            final t = v?.trim() ?? '';
                            if (t.isEmpty) return 'Enter your business address';
                            if (t.length > 300) return 'Keep it under 300 characters';
                            return null;
                          },
                        ),
                        // Buyers in the same district see this store first.
                        _DropdownField(
                          label: 'District',
                          hint: 'Select district',
                          icon: Icons.map_outlined,
                          requiredMessage: 'Select your district',
                          value: _district,
                          options: bdDistrictNames,
                          enabled: !busy,
                          onChanged: (v) => setState(() => _district = v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _Section(
                    title: 'About your store',
                    subtitle: 'Optional, shown on the About tab of your store page.',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AuthTextField(
                          controller: _aboutCtrl,
                          label: 'About',
                          hint: 'What you make or supply, who you work with, how you ship…',
                          icon: Icons.notes_rounded,
                          enabled: !busy,
                          textCapitalization: TextCapitalization.sentences,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          maxLines: 5,
                          maxLength: 2000,
                        ),
                        AuthTextField(
                          controller: _yearCtrl,
                          label: 'Year Established',
                          hint: 'e.g. 2015',
                          icon: Icons.calendar_today_outlined,
                          enabled: !busy,
                          keyboardType: TextInputType.number,
                          validator: (v) {
                            final t = v?.trim() ?? '';
                            if (t.isEmpty) return null;
                            final year = int.tryParse(t);
                            final now = DateTime.now().year;
                            if (year == null || year < 1900 || year > now) {
                              return 'Enter a year between 1900 and $now';
                            }
                            return null;
                          },
                        ),
                        _CategoryPicker(
                          choices: _categoryChoices,
                          selected: _categories,
                          max: _maxCategories,
                          enabled: !busy,
                          onToggle: (c) => setState(() {
                            final i = _categories.indexWhere((x) => x.toLowerCase() == c.toLowerCase());
                            if (i != -1) {
                              _categories.removeAt(i);
                            } else if (_categories.length < _maxCategories) {
                              _categories.add(c);
                            }
                          }),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            AuthPrimaryButton(
              label: _isFirstTime ? 'Save & Continue' : 'Save Changes',
              onPressed: _save,
              isLoading: busy,
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _Section extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget child;

  const _Section({required this.title, required this.subtitle, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: AppTheme.authShadowColor, blurRadius: 20, offset: Offset(0, 6))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(subtitle, style: GoogleFonts.inter(color: AppTheme.authTextSecondary, fontSize: 12.5, height: 1.4)),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

class _BrandingEditor extends StatelessWidget {
  final String? logoUrl;
  final String? coverUrl;
  final bool uploadingLogo;
  final bool uploadingCover;
  final bool enabled;
  final VoidCallback onPickLogo;
  final VoidCallback onPickCover;
  final VoidCallback onRemoveLogo;
  final VoidCallback onRemoveCover;

  const _BrandingEditor({
    required this.logoUrl,
    required this.coverUrl,
    required this.uploadingLogo,
    required this.uploadingCover,
    required this.enabled,
    required this.onPickLogo,
    required this.onPickCover,
    required this.onRemoveLogo,
    required this.onRemoveCover,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _label('Cover photo', 'Wide image, at least 1200 × 400'),
          const SizedBox(height: 8),
          _ImageBox(
            url: coverUrl,
            uploading: uploadingCover,
            height: 120,
            emptyText: 'Add cover photo',
            enabled: enabled,
            onPick: onPickCover,
            onRemove: onRemoveCover,
          ),
          const SizedBox(height: 16),
          _label('Logo', 'Square image'),
          const SizedBox(height: 8),
          SizedBox(
            width: 104,
            child: _ImageBox(
              url: logoUrl,
              uploading: uploadingLogo,
              height: 104,
              emptyText: 'Add logo',
              enabled: enabled,
              onPick: onPickLogo,
              onRemove: onRemoveLogo,
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String text, String hint) {
    return Text.rich(
      TextSpan(
        text: text,
        style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 12.5, fontWeight: FontWeight.w700),
        children: [
          TextSpan(
            text: '  $hint',
            style: GoogleFonts.inter(color: AppTheme.authTextMuted, fontSize: 11.5, fontWeight: FontWeight.w400),
          ),
        ],
      ),
    );
  }
}

class _ImageBox extends StatelessWidget {
  final String? url;
  final bool uploading;
  final double height;
  final String emptyText;
  final bool enabled;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  const _ImageBox({
    required this.url,
    required this.uploading,
    required this.height,
    required this.emptyText,
    required this.enabled,
    required this.onPick,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final hasImage = url != null && url!.isNotEmpty;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Material(
        color: AppTheme.authInputBg,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled && !uploading ? onPick : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasImage)
                Image.network(url!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())
              else
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.authInputBorder),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    emptyText,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(color: AppTheme.authTextSecondary, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              if (uploading)
                const ColoredBox(
                  color: Color(0x88FFFFFF),
                  child: Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.4, color: AppTheme.authNavy),
                    ),
                  ),
                ),
              if (hasImage && !uploading && enabled)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Row(
                    children: [
                      _roundButton(Icons.edit_outlined, 'Change', onPick),
                      const SizedBox(width: 6),
                      _roundButton(Icons.close_rounded, 'Remove', onRemove),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _roundButton(IconData icon, String tooltip, VoidCallback onTap) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(),
        elevation: 1,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 16, color: AppTheme.authNavy),
          ),
        ),
      ),
    );
  }
}

class _CategoryPicker extends StatelessWidget {
  final List<String> choices;
  final List<String> selected;
  final int max;
  final bool enabled;
  final ValueChanged<String> onToggle;

  const _CategoryPicker({
    required this.choices,
    required this.selected,
    required this.max,
    required this.enabled,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    bool isSelected(String c) => selected.any((x) => x.toLowerCase() == c.toLowerCase());
    final full = selected.length >= max;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: 'Main Categories',
              style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 12.5, fontWeight: FontWeight.w700),
              children: [
                TextSpan(
                  text: '  ${selected.length}/$max selected',
                  style: GoogleFonts.inter(color: AppTheme.authTextMuted, fontSize: 11.5, fontWeight: FontWeight.w400),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in choices)
                FilterChip(
                  label: Text(c),
                  selected: isSelected(c),
                  onSelected: !enabled || (full && !isSelected(c)) ? null : (_) => onToggle(c),
                  showCheckmark: false,
                  labelStyle: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isSelected(c) ? AppTheme.authNavy : AppTheme.authTextSecondary,
                  ),
                  backgroundColor: AppTheme.authInputBg,
                  selectedColor: AppTheme.authYellow,
                  side: BorderSide(color: isSelected(c) ? AppTheme.authYellow : AppTheme.authInputBorder),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReadOnlyEmail extends StatelessWidget {
  final String email;

  const _ReadOnlyEmail({required this.email});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Login Email',
            style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            decoration: BoxDecoration(
              color: AppTheme.authInputBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.authInputBorder),
            ),
            child: Row(
              children: [
                const Icon(Icons.mail_outline_rounded, size: 20, color: AppTheme.authTextMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    email,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(color: AppTheme.authTextSecondary, fontSize: 14.5, fontWeight: FontWeight.w600),
                  ),
                ),
                const Icon(Icons.lock_outline_rounded, size: 16, color: AppTheme.authTextMuted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A labelled dropdown in the store form's style.
class _DropdownField extends StatelessWidget {
  final String label;
  final String hint;
  final IconData icon;
  final String requiredMessage;
  final String? value;
  final List<String> options;
  final bool enabled;
  final ValueChanged<String?> onChanged;

  const _DropdownField({
    required this.label,
    required this.hint,
    required this.icon,
    required this.requiredMessage,
    required this.value,
    required this.options,
    required this.enabled,
    required this.onChanged,
  });

  OutlineInputBorder _border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: value,
            onChanged: enabled ? onChanged : null,
            validator: (v) => v == null ? requiredMessage : null,
            isExpanded: true,
            borderRadius: BorderRadius.circular(14),
            dropdownColor: Colors.white,
            style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 14.5, fontWeight: FontWeight.w600),
            hint: Text(hint, style: GoogleFonts.inter(color: AppTheme.authTextMuted, fontSize: 14)),
            items: [for (final o in options) DropdownMenuItem(value: o, child: Text(o))],
            decoration: InputDecoration(
              filled: true,
              fillColor: AppTheme.authInputBg,
              prefixIcon: Icon(icon, size: 20, color: AppTheme.authTextSecondary),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              errorStyle: GoogleFonts.inter(color: AppTheme.authErrorText, fontSize: 12, fontWeight: FontWeight.w500),
              border: _border(AppTheme.authInputBorder),
              enabledBorder: _border(AppTheme.authInputBorder),
              disabledBorder: _border(AppTheme.authInputBorder),
              focusedBorder: _border(AppTheme.authOtpActiveBorder, 1.4),
              errorBorder: _border(AppTheme.authErrorText, 1.2),
              focusedErrorBorder: _border(AppTheme.authErrorText, 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
