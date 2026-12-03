import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/widgets/round_back_icon.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:meet_my_app_seller/theme/app_theme.dart';

/// Shared layout for every auth screen: yellow brand header, a white form
/// card overlapping it, and the legal footer.
class AuthScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> children;

  /// Shows a back arrow. Defaults to whether there is a route to go back to.
  final bool? showBack;
  final VoidCallback? onBack;

  const AuthScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    this.showBack,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;
    final canGoBack = showBack ?? Navigator.of(context).canPop();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: AppTheme.authPageBg,
        body: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: double.infinity,
                      height: topPadding + 280,
                      color: AppTheme.authYellow,
                    ),
                    Column(
                      children: [
                        SizedBox(height: topPadding + 10),
                        _TopBar(
                          showBack: canGoBack,
                          onBack: onBack ?? () => Navigator.maybePop(context),
                        ),
                        const SizedBox(height: 8),
                        const _Brand(),
                        const SizedBox(height: 24),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: _FormCard(title: title, subtitle: subtitle, children: children),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                const _Footer(),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Text field styled for auth forms. Use inside a [Form] for validation.
class AuthTextField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final bool isPassword;
  final bool enabled;
  final TextInputType keyboardType;
  final TextInputAction textInputAction;
  final Iterable<String>? autofillHints;
  final TextCapitalization textCapitalization;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onFieldSubmitted;

  /// More than 1 makes a multi-line field (the icon is then hidden).
  final int maxLines;

  /// Shows a character counter and stops input at this length.
  final int? maxLength;

  const AuthTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.isPassword = false,
    this.enabled = true,
    this.keyboardType = TextInputType.text,
    this.textInputAction = TextInputAction.next,
    this.autofillHints,
    this.textCapitalization = TextCapitalization.none,
    this.validator,
    this.onFieldSubmitted,
    this.maxLines = 1,
    this.maxLength,
  });

  @override
  State<AuthTextField> createState() => _AuthTextFieldState();
}

class _AuthTextFieldState extends State<AuthTextField> {
  bool _obscured = true;

  OutlineInputBorder _border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );

  @override
  Widget build(BuildContext context) {
    final textStyle = GoogleFonts.inter(
      color: AppTheme.authNavy,
      fontSize: 14.5,
      fontWeight: FontWeight.w600,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.label,
            style: GoogleFonts.inter(
              color: AppTheme.authNavy,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: widget.controller,
            enabled: widget.enabled,
            obscureText: widget.isPassword && _obscured,
            maxLines: widget.isPassword ? 1 : widget.maxLines,
            maxLength: widget.maxLength,
            keyboardType: widget.keyboardType,
            textInputAction: widget.textInputAction,
            textCapitalization: widget.textCapitalization,
            autofillHints: widget.autofillHints,
            autocorrect: !widget.isPassword && widget.keyboardType != TextInputType.emailAddress,
            enableSuggestions: !widget.isPassword,
            validator: widget.validator,
            onFieldSubmitted: widget.onFieldSubmitted,
            style: textStyle,
            decoration: InputDecoration(
              filled: true,
              fillColor: AppTheme.authInputBg,
              hintText: widget.hint,
              hintStyle: GoogleFonts.inter(
                color: AppTheme.authTextMuted,
                fontSize: 14,
                fontWeight: FontWeight.w400,
              ),
              prefixIcon: widget.maxLines > 1
                  ? null
                  : Icon(widget.icon, size: 20, color: AppTheme.authTextSecondary),
              suffixIcon: widget.isPassword
                  ? IconButton(
                      tooltip: _obscured ? 'Show password' : 'Hide password',
                      icon: Icon(
                        _obscured ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        size: 20,
                        color: AppTheme.authTextSecondary,
                      ),
                      onPressed: () => setState(() => _obscured = !_obscured),
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              errorStyle: GoogleFonts.inter(
                color: AppTheme.authErrorText,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
              errorMaxLines: 2,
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

class AuthPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;

  const AuthPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.authYellow,
          disabledBackgroundColor: AppTheme.authYellow.withValues(alpha: 0.6),
          foregroundColor: AppTheme.authNavy,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: AppTheme.authNavy),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: GoogleFonts.inter(
                      color: AppTheme.authNavy,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward_rounded, size: 18, color: AppTheme.authNavy),
                ],
              ),
      ),
    );
  }
}

/// Red banner for errors returned by the server (wrong password etc.).
class AuthErrorBanner extends StatelessWidget {
  final String message;

  const AuthErrorBanner(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.authErrorBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, size: 18, color: AppTheme.authErrorText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.inter(
                color: AppTheme.authErrorText,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared client-side validators for auth forms.
abstract final class AuthValidators {
  static final RegExp _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'Enter your email address';
    if (!_email.hasMatch(v)) return 'Enter a valid email address';
    return null;
  }

  static String? Function(String?) required(String message) {
    return (value) => (value?.trim().isEmpty ?? true) ? message : null;
  }
}

// ─────────────────────────────────────────────────────────────────────────────

class _TopBar extends StatelessWidget {
  final bool showBack;
  final VoidCallback onBack;

  const _TopBar({required this.showBack, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (showBack)
            IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              icon: const RoundBackIcon(),
            )
          else
            const SizedBox(width: 48, height: 48),
          TextButton(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Need help? Contact support@meetmyproduct.com'),
                behavior: SnackBarBehavior.floating,
              ),
            ),
            style: TextButton.styleFrom(foregroundColor: AppTheme.authNavy),
            child: Text(
              'Help',
              style: GoogleFonts.inter(
                color: AppTheme.authNavy,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Image.asset(
          'assets/images/logo.png',
          height: 56,
          fit: BoxFit.contain,
          color: AppTheme.authNavy,
          colorBlendMode: BlendMode.srcIn,
          errorBuilder: (_, _, _) => Text(
            'meet my product',
            style: GoogleFonts.inter(
              color: AppTheme.authNavy,
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.6,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Connect with trusted suppliers and buyers',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            color: AppTheme.authNavy,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(
            color: AppTheme.authPillBg,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            'SELLER CENTRE  ·  BANGLADESH',
            style: GoogleFonts.inter(
              color: AppTheme.authNavy,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
        ),
      ],
    );
  }
}

class _FormCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> children;

  const _FormCard({required this.title, required this.subtitle, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
      decoration: BoxDecoration(
        color: AppTheme.cardColor,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(color: AppTheme.authShadowColor, blurRadius: 24, offset: Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.inter(
              color: AppTheme.authNavy,
              fontSize: 25,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: GoogleFonts.inter(
              color: AppTheme.authTextSecondary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 24),
          ...children,
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Text(
        'By continuing, you agree to our Terms of Service and Privacy Policy.\n'
        '© 2026 MeetMyProduct Bangladesh Ltd.',
        textAlign: TextAlign.center,
        style: GoogleFonts.inter(
          color: AppTheme.authTextMuted,
          fontSize: 11,
          height: 1.5,
        ),
      ),
    );
  }
}
