import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/screens/auth/check_email_screen.dart';
import 'package:meet_my_app_seller/theme/app_theme.dart';
import 'package:meet_my_app_seller/widgets/auth/auth_scaffold.dart';
import 'package:provider/provider.dart';

/// Login with email and password, or create an account. A login link by
/// email is still available as an alternative.
class EmailLoginScreen extends StatefulWidget {
  const EmailLoginScreen({super.key});

  @override
  State<EmailLoginScreen> createState() => _EmailLoginScreenState();
}

class _EmailLoginScreenState extends State<EmailLoginScreen> {
  static const int _minPassword = 8;

  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _signUp = false;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  String get _email => _emailCtrl.text.trim().toLowerCase();

  void _setMode(bool signUp) {
    setState(() {
      _signUp = signUp;
      _error = null;
      _info = null;
      _confirmCtrl.clear();
    });
    _formKey.currentState?.reset();
  }

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _info = null;
    });
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final auth = context.read<AuthProvider>();

    if (!_signUp) {
      final error = await auth.signInWithPassword(_email, _passwordCtrl.text);
      if (mounted && error != null) setState(() => _error = error);
      // On success AuthGate switches to the app.
      return;
    }

    final (error, confirmEmail) = await auth.signUpWithPassword(_email, _passwordCtrl.text);
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
    } else if (confirmEmail) {
      setState(() {
        _signUp = false;
        _info = 'Account created. Open the confirmation link we emailed to $_email, then log in here.';
      });
    }
  }

  Future<void> _forgotPassword() async {
    setState(() {
      _error = null;
      _info = null;
    });
    final emailError = AuthValidators.email(_emailCtrl.text);
    if (emailError != null) {
      setState(() => _error = 'Enter your email above first, then tap "Forgot password?".');
      return;
    }
    final error = await context.read<AuthProvider>().sendPasswordReset(_email);
    if (!mounted) return;
    setState(() {
      if (error != null) {
        _error = error;
      } else {
        _info = 'We emailed a link to $_email. Open it to choose a new password.';
      }
    });
  }

  Future<void> _loginLink() async {
    setState(() {
      _error = null;
      _info = null;
    });
    final emailError = AuthValidators.email(_emailCtrl.text);
    if (emailError != null) {
      setState(() => _error = 'Enter your email above first.');
      return;
    }
    final error = await context.read<AuthProvider>().sendLoginLink(_email);
    if (!mounted) return;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CheckEmailScreen(email: _email)));
  }

  String? _validatePassword(String? v) {
    final value = v ?? '';
    if (value.isEmpty) return 'Enter your password';
    if (_signUp && value.length < _minPassword) return 'Use at least $_minPassword characters';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final busy = auth.isBusy;
    // A failed email link can land here when it cold-starts the app.
    final error = _error ?? auth.linkError;

    return AuthScaffold(
      title: _signUp ? 'Create account' : 'Welcome back',
      subtitle: _signUp ? 'Start selling with your business email' : 'Log in to your seller account',
      showBack: false,
      children: [
        if (error != null) AuthErrorBanner(error),
        if (_info != null) _InfoBanner(_info!),
        Form(
          key: _formKey,
          child: AutofillGroup(
            child: Column(
              children: [
                AuthTextField(
                  controller: _emailCtrl,
                  label: 'Business Email',
                  hint: 'you@company.com',
                  icon: Icons.mail_outline_rounded,
                  enabled: !busy,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.email],
                  validator: AuthValidators.email,
                ),
                AuthTextField(
                  controller: _passwordCtrl,
                  label: 'Password',
                  hint: _signUp ? 'At least $_minPassword characters' : 'Your password',
                  icon: Icons.lock_outline_rounded,
                  isPassword: true,
                  enabled: !busy,
                  textInputAction: _signUp ? TextInputAction.next : TextInputAction.done,
                  autofillHints: [_signUp ? AutofillHints.newPassword : AutofillHints.password],
                  validator: _validatePassword,
                  onFieldSubmitted: _signUp ? null : (_) => _submit(),
                ),
                if (_signUp)
                  AuthTextField(
                    controller: _confirmCtrl,
                    label: 'Confirm password',
                    hint: 'Type it again',
                    icon: Icons.lock_outline_rounded,
                    isPassword: true,
                    enabled: !busy,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.newPassword],
                    validator: (v) => v != _passwordCtrl.text ? 'Passwords do not match' : null,
                    onFieldSubmitted: (_) => _submit(),
                  ),
              ],
            ),
          ),
        ),
        if (!_signUp)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: busy ? null : _forgotPassword,
              style: TextButton.styleFrom(foregroundColor: AppTheme.authLinkBrown),
              child: Text('Forgot password?', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ),
        const SizedBox(height: 4),
        AuthPrimaryButton(
          label: _signUp ? 'Create Account' : 'Log In',
          onPressed: _submit,
          isLoading: busy,
        ),
        const SizedBox(height: 14),
        Center(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                _signUp ? 'Already have an account?' : 'New here?',
                style: GoogleFonts.inter(color: AppTheme.authTextSecondary, fontSize: 13),
              ),
              TextButton(
                onPressed: busy ? null : () => _setMode(!_signUp),
                style: TextButton.styleFrom(foregroundColor: AppTheme.authNavy),
                child: Text(
                  _signUp ? 'Log in' : 'Create an account',
                  style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        if (!_signUp)
          Center(
            child: TextButton(
              onPressed: busy ? null : _loginLink,
              style: TextButton.styleFrom(foregroundColor: AppTheme.authTextSecondary),
              child: Text('Email me a login link instead', style: GoogleFonts.inter(fontSize: 12.5)),
            ),
          ),
      ],
    );
  }
}

class _InfoBanner extends StatelessWidget {
  final String text;
  const _InfoBanner(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
      decoration: BoxDecoration(color: AppTheme.authInfoStripBg, borderRadius: BorderRadius.circular(12)),
      child: Text(
        text,
        style: GoogleFonts.inter(color: AppTheme.authLinkBrown, fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.4),
      ),
    );
  }
}

/// Shown after opening a "reset password" link: choose a new password.
class SetNewPasswordScreen extends StatefulWidget {
  const SetNewPasswordScreen({super.key});

  @override
  State<SetNewPasswordScreen> createState() => _SetNewPasswordScreenState();
}

class _SetNewPasswordScreenState extends State<SetNewPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final error = await context.read<AuthProvider>().setNewPassword(_passwordCtrl.text);
    if (mounted && error != null) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return AuthScaffold(
      title: 'New password',
      subtitle: 'Choose a new password for ${auth.email ?? 'your account'}',
      showBack: false,
      children: [
        if (_error != null) AuthErrorBanner(_error!),
        Form(
          key: _formKey,
          child: Column(
            children: [
              AuthTextField(
                controller: _passwordCtrl,
                label: 'New password',
                hint: 'At least 8 characters',
                icon: Icons.lock_outline_rounded,
                isPassword: true,
                enabled: !auth.isBusy,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.newPassword],
                validator: (v) => (v ?? '').length < 8 ? 'Use at least 8 characters' : null,
              ),
              AuthTextField(
                controller: _confirmCtrl,
                label: 'Confirm password',
                hint: 'Type it again',
                icon: Icons.lock_outline_rounded,
                isPassword: true,
                enabled: !auth.isBusy,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                validator: (v) => v != _passwordCtrl.text ? 'Passwords do not match' : null,
                onFieldSubmitted: (_) => _save(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        AuthPrimaryButton(label: 'Save Password', onPressed: _save, isLoading: auth.isBusy),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: auth.isBusy ? null : auth.signOut,
            child: Text('Cancel', style: GoogleFonts.inter(color: AppTheme.authTextSecondary)),
          ),
        ),
      ],
    );
  }
}
