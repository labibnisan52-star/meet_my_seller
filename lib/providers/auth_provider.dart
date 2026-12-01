import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:meet_my_app_seller/models/seller_model.dart';
import 'package:meet_my_app_seller/services/auth_service.dart';
import 'package:meet_my_app_seller/services/seller_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent, AuthState;

enum AuthStatus {
  /// No session: show the login screen.
  signedOut,

  /// Session exists, seller profile is being loaded from the backend.
  loadingProfile,

  /// Session exists but the profile could not be loaded (offline, server down).
  profileError,

  /// Ready: session and seller profile are both available.
  signedIn,
}

/// Owns the login session and the signed-in seller's profile.
///
/// Action methods return `null` on success or a user-facing error message.
class AuthProvider extends ChangeNotifier {
  AuthProvider({AuthService? authService, SellerService? sellerService})
      : _authService = authService ?? AuthService(),
        _sellerService = sellerService ?? SellerService() {
    _subscription = _authService.onAuthStateChange.listen(
      _onAuthStateChange,
      // Errors from an opened email link (expired, already used, ...).
      onError: (Object error) {
        _linkError = AuthService.describe(error);
        notifyListeners();
      },
    );
    if (_authService.currentSession != null) _loadSeller();
  }

  final AuthService _authService;
  final SellerService _sellerService;
  late final StreamSubscription<AuthState> _subscription;

  Seller? _seller;
  String? _profileError;
  String? _linkError;
  bool _isBusy = false;
  Future<void>? _sellerLoad;

  Seller? get seller => _seller;
  String? get email => _authService.currentUser?.email;
  String? get profileError => _profileError;

  /// Why the last opened login link failed, if it did. Cleared by
  /// [clearLinkError] or by requesting a new link.
  String? get linkError => _linkError;

  void clearLinkError() {
    if (_linkError == null) return;
    _linkError = null;
    notifyListeners();
  }

  /// True while a login or profile request is in flight.
  bool get isBusy => _isBusy;

  AuthStatus get status {
    if (_authService.currentSession == null) return AuthStatus.signedOut;
    if (_seller != null) return AuthStatus.signedIn;
    if (_profileError != null) return AuthStatus.profileError;
    return AuthStatus.loadingProfile;
  }

  /// True after the user opened a "reset password" link: they are logged in
  /// and must choose a new password before using the app.
  bool _needsNewPassword = false;
  bool get needsNewPassword => _needsNewPassword;

  void _onAuthStateChange(AuthState state) {
    final session = state.session;
    if (session != null) _linkError = null;
    if (state.event == AuthChangeEvent.passwordRecovery) _needsNewPassword = true;
    if (state.event == AuthChangeEvent.signedOut || session == null) {
      _seller = null;
      _profileError = null;
      notifyListeners();
      return;
    }
    if (_seller?.id != session.user.id) {
      _seller = null;
      _loadSeller();
    } else {
      notifyListeners();
    }
  }

  /// Loads (or reloads) the seller profile. Concurrent calls share one request.
  Future<void> _loadSeller() {
    return _sellerLoad ??= () async {
      _profileError = null;
      notifyListeners();
      try {
        final seller = await _sellerService.fetchMe();
        // Ignore the result if the user signed out meanwhile.
        if (_authService.currentUser?.id == seller.id) _seller = seller;
      } catch (e) {
        if (_authService.currentSession != null) _profileError = e.toString();
      } finally {
        _sellerLoad = null;
        notifyListeners();
      }
    }();
  }

  Future<void> retryLoadProfile() => _loadSeller();

  /// Emails a login link (creates the account on first use). The session
  /// starts when the user opens the link; AuthGate then shows the app.
  Future<String?> sendLoginLink(String email) {
    _linkError = null;
    return _run(() => _authService.sendLoginLink(email));
  }

  Future<String?> signInWithPassword(String email, String password) {
    _linkError = null;
    return _run(() => _authService.signInWithPassword(email, password));
  }

  /// Returns (error, confirmEmail): confirmEmail is true when the account was
  /// created but Supabase wants the email confirmed before logging in.
  Future<(String?, bool)> signUpWithPassword(String email, String password) async {
    _linkError = null;
    var loggedIn = false;
    final error = await _run(() async {
      loggedIn = await _authService.signUpWithPassword(email, password);
    });
    return (error, error == null && !loggedIn);
  }

  Future<String?> sendPasswordReset(String email) => _run(() => _authService.sendPasswordReset(email));

  Future<String?> setNewPassword(String password) async {
    final error = await _run(() => _authService.updatePassword(password));
    if (error == null) {
      _needsNewPassword = false;
      notifyListeners();
    }
    return error;
  }

  Future<String?> updateSeller(Map<String, dynamic> changes) {
    return _run(() async {
      _seller = await _sellerService.updateMe(changes);
    });
  }

  Future<void> signOut() async {
    _needsNewPassword = false;
    try {
      await _authService.signOut();
    } catch (_) {
      // Local session is cleared even if the server call fails.
    }
  }

  Future<String?> _run(Future<void> Function() action) async {
    _isBusy = true;
    notifyListeners();
    try {
      await action();
      return null;
    } on AuthFailure catch (e) {
      return e.message;
    } catch (e) {
      return e.toString();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
