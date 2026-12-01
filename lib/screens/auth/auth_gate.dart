import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/screens/auth/email_login_screen.dart';
import 'package:meet_my_app_seller/screens/seller/seller_main_screen.dart';
import 'package:meet_my_app_seller/theme/app_theme.dart';
import 'package:provider/provider.dart';

/// Root widget: shows login when signed out and the seller app when signed
/// in. It reacts to session changes, so sign-in / sign-out / expired tokens
/// need no manual navigation.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  AuthStatus? _previous;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final status = auth.status;

    // Crossing the signed-in/signed-out line (an email link logged the user
    // in, or logout / expired token): close screens pushed on top, such as
    // "Check your email", so the new root screen is visible.
    final wasSignedOut = _previous == AuthStatus.signedOut;
    final isSignedOut = status == AuthStatus.signedOut;
    if (_previous != null && wasSignedOut != isSignedOut) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
      });
    }
    _previous = status;

    // Opened a "reset password" link: choose the new password first.
    if (auth.needsNewPassword && status != AuthStatus.signedOut) {
      return const SetNewPasswordScreen();
    }

    return switch (status) {
      AuthStatus.signedOut => const EmailLoginScreen(),
      AuthStatus.signedIn => const SellerMainScreen(),
      AuthStatus.loadingProfile => const _Splash(),
      AuthStatus.profileError => _ProfileErrorView(
          message: auth.profileError ?? 'Something went wrong.',
          onRetry: auth.retryLoadProfile,
          onSignOut: auth.signOut,
        ),
    };
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppTheme.authYellow,
      body: Center(
        child: CircularProgressIndicator(color: AppTheme.authNavy, strokeWidth: 2.6),
      ),
    );
  }
}

class _ProfileErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  const _ProfileErrorView({
    required this.message,
    required this.onRetry,
    required this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.authPageBg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 52, color: AppTheme.authTextMuted),
              const SizedBox(height: 18),
              Text(
                "Couldn't load your account",
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(color: AppTheme.authNavy, fontSize: 19, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(color: AppTheme.authTextSecondary, fontSize: 13.5, height: 1.4),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: onRetry,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.authYellow,
                    foregroundColor: AppTheme.authNavy,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text('Try Again', style: GoogleFonts.inter(fontWeight: FontWeight.w700)),
                ),
              ),
              TextButton(
                onPressed: onSignOut,
                style: TextButton.styleFrom(foregroundColor: AppTheme.authTextSecondary),
                child: Text('Log out', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
