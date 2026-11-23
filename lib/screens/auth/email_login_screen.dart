import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/screens/auth/check_email_screen.dart';
import 'package:meet_my_app_seller/theme/app_theme.dart';
import 'package:meet_my_app_seller/widgets/auth/auth_scaffold.dart';
import 'package:provider/provider.dart';

/// Step 1 of login: enter email to receive a login link. New sellers get an
/// account automatically.
class EmailLoginScreen extends StatefulWidget {
  const EmailLoginScreen({super.key});

  @override
  State<EmailLoginScreen> createState() => _EmailLoginScreenState();
}

class _EmailLoginScreenState extends State<EmailLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    final email = _emailCtrl.text.trim().toLowerCase();
    final error = await context.read<AuthProvider>().sendLoginLink(email);
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => CheckEmailScreen(email: email)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final busy = auth.isBusy;
    // A failed link can land here when it cold-starts the app.
    final error = _error ?? auth.linkError;

    return AuthScaffold(
      title: 'Welcome',
      subtitle: 'Log in or create your seller account with your email',
      showBack: false,
      children: [
        if (error != null) AuthErrorBanner(error),
        Form(
          key: _formKey,
          child: AuthTextField(
            controller: _emailCtrl,
            label: 'Business Email',
            hint: 'you@company.com',
            icon: Icons.mail_outline_rounded,
            enabled: !busy,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            validator: AuthValidators.email,
            onFieldSubmitted: (_) => _submit(),
          ),
        ),
        const SizedBox(height: 4),
        AuthPrimaryButton(label: 'Send Login Link', onPressed: _submit, isLoading: busy),
        const SizedBox(height: 16),
        Center(
          child: Text(
            "We'll email you a secure login link. No password needed.",
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(color: AppTheme.authTextSecondary, fontSize: 12),
          ),
        ),
        const SizedBox(height: 18),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
          decoration: BoxDecoration(
            color: AppTheme.authInfoStripBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'New here? Your seller account is created automatically.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              color: AppTheme.authLinkBrown,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
