import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/theme/app_theme.dart';
import 'package:meet_my_app_seller/widgets/auth/auth_scaffold.dart';
import 'package:provider/provider.dart';

/// Step 2 of login: wait for the user to open the emailed link.
///
/// Nothing needs to happen here when they do: the link opens the app,
/// supabase_flutter starts the session, and AuthGate closes this screen.
class CheckEmailScreen extends StatefulWidget {
  final String email;

  const CheckEmailScreen({super.key, required this.email});

  @override
  State<CheckEmailScreen> createState() => _CheckEmailScreenState();
}

class _CheckEmailScreenState extends State<CheckEmailScreen> {
  /// Supabase allows one email per address every 60 seconds.
  static const int _resendCooldownSeconds = 60;

  String? _error;
  int _resendIn = _resendCooldownSeconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startCooldown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _resendIn = _resendCooldownSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _resendIn <= 1) {
        t.cancel();
        if (mounted) setState(() => _resendIn = 0);
        return;
      }
      setState(() => _resendIn--);
    });
  }

  Future<void> _resend() async {
    setState(() => _error = null);
    final error = await context.read<AuthProvider>().sendLoginLink(widget.email);
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    _startCooldown();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('A new login link has been sent.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _changeEmail() {
    context.read<AuthProvider>().clearLinkError();
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final busy = auth.isBusy;
    final error = _error ?? auth.linkError;
    final canResend = !busy && _resendIn == 0;

    return AuthScaffold(
      title: 'Check your email',
      subtitle: 'Check your email for the login link.',
      onBack: _changeEmail,
      children: [
        if (error != null) AuthErrorBanner(error),
        Center(
          child: Container(
            width: 68,
            height: 68,
            decoration: const BoxDecoration(
              color: AppTheme.authInfoStripBg,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.mark_email_unread_outlined, size: 32, color: AppTheme.authLinkBrown),
          ),
        ),
        const SizedBox(height: 18),
        Text.rich(
          TextSpan(
            text: 'We sent a login link to\n',
            children: [
              TextSpan(
                text: widget.email,
                style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.authNavy),
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(color: AppTheme.authTextSecondary, fontSize: 13.5, height: 1.5),
        ),
        const SizedBox(height: 20),
        const _Steps(),
        const SizedBox(height: 22),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: OutlinedButton(
            onPressed: canResend ? _resend : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.authNavy,
              side: BorderSide(
                color: canResend ? AppTheme.authOtpActiveBorder : AppTheme.authInputBorder,
              ),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: AppTheme.authNavy),
                  )
                : Text(
                    _resendIn > 0 ? 'Resend link in ${_resendIn}s' : 'Resend login link',
                    style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            onPressed: busy ? null : _changeEmail,
            style: TextButton.styleFrom(foregroundColor: AppTheme.authLinkBrown),
            child: Text(
              'Use a different email',
              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps();

  static const _items = [
    'Open the email from Supabase Auth on this phone',
    'Tap the link — the app opens and logs you in',
    "Can't find it? Check your spam or promotions folder",
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
      decoration: BoxDecoration(
        color: AppTheme.authInputBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.authInputBorder),
      ),
      child: Column(
        children: [
          for (var i = 0; i < _items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: AppTheme.authYellow, shape: BoxShape.circle),
                    child: Text(
                      '${i + 1}',
                      style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _items[i],
                      style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 12.5, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
