import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/theme/app_theme.dart';
import 'package:meet_my_app_seller/widgets/auth/auth_scaffold.dart';
import 'package:provider/provider.dart';

/// Lets a seller fill in (or edit) their business details. Opened from the
/// Profile tab; all fields are required for the profile to count as complete.
class CompleteProfileScreen extends StatefulWidget {
  const CompleteProfileScreen({super.key});

  @override
  State<CompleteProfileScreen> createState() => _CompleteProfileScreenState();
}

class _CompleteProfileScreenState extends State<CompleteProfileScreen> {
  static const List<String> _businessTypes = [
    'Manufacturer',
    'Wholesaler',
    'Distributor',
    'Trading Company',
    'Importer',
    'Exporter',
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _companyCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  String? _businessType;
  String? _error;

  @override
  void initState() {
    super.initState();
    final seller = context.read<AuthProvider>().seller;
    _companyCtrl = TextEditingController(text: seller?.companyName ?? '');
    _nameCtrl = TextEditingController(text: seller?.contactName ?? '');
    _phoneCtrl = TextEditingController(text: seller?.phone ?? '');
    _addressCtrl = TextEditingController(text: seller?.address ?? '');
    final type = seller?.businessType;
    _businessType = _businessTypes.contains(type) ? type : null;
  }

  @override
  void dispose() {
    for (final c in [_companyCtrl, _nameCtrl, _phoneCtrl, _addressCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _isFirstTime => !(context.read<AuthProvider>().seller?.profileComplete ?? false);

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    final wasFirstTime = _isFirstTime;
    final error = await context.read<AuthProvider>().updateSeller({
      'company_name': _companyCtrl.text.trim(),
      'contact_name': _nameCtrl.text.trim(),
      'phone': _normalisePhone(_phoneCtrl.text),
      'business_type': _businessType,
      'address': _addressCtrl.text.trim(),
    });
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(wasFirstTime ? 'Profile completed. Your store is ready!' : 'Profile updated.'),
      behavior: SnackBarBehavior.floating,
    ));
    Navigator.of(context).pop();
  }

  static final RegExp _bdMobile = RegExp(r'^(?:\+?880|0)?(1[3-9]\d{8})$');

  /// Stores numbers in one format: +8801XXXXXXXXX.
  static String _normalisePhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[\s-]'), '');
    final match = _bdMobile.firstMatch(digits);
    return match == null ? digits : '+880${match.group(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.watch<AuthProvider>().isBusy;
    final email = context.watch<AuthProvider>().email ?? '';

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
            Text(
              'Buyers see these details on your store page. Complete them to build trust and get more inquiries.',
              style: GoogleFonts.inter(color: AppTheme.authTextSecondary, fontSize: 13, height: 1.45),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(color: AppTheme.authShadowColor, blurRadius: 20, offset: Offset(0, 6)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_error != null) AuthErrorBanner(_error!),
                  _ReadOnlyEmail(email: email),
                  Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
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
                          validator: AuthValidators.required('Enter the contact person\'s name'),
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
                        _BusinessTypeField(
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
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.fullStreetAddress],
                          validator: (v) {
                            final t = v?.trim() ?? '';
                            if (t.isEmpty) return 'Enter your business address';
                            if (t.length > 300) return 'Keep it under 300 characters';
                            return null;
                          },
                          onFieldSubmitted: (_) => _save(),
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

class _BusinessTypeField extends StatelessWidget {
  final String? value;
  final List<String> options;
  final bool enabled;
  final ValueChanged<String?> onChanged;

  const _BusinessTypeField({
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
            'Business Type',
            style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: value,
            onChanged: enabled ? onChanged : null,
            validator: (v) => v == null ? 'Select your business type' : null,
            isExpanded: true,
            borderRadius: BorderRadius.circular(14),
            dropdownColor: Colors.white,
            style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 14.5, fontWeight: FontWeight.w600),
            hint: Text(
              'Select type',
              style: GoogleFonts.inter(color: AppTheme.authTextMuted, fontSize: 14),
            ),
            items: [
              for (final o in options) DropdownMenuItem(value: o, child: Text(o)),
            ],
            decoration: InputDecoration(
              filled: true,
              fillColor: AppTheme.authInputBg,
              prefixIcon: const Icon(Icons.business_center_outlined, size: 20, color: AppTheme.authTextSecondary),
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
