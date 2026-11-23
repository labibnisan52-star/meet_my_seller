import 'package:flutter_test/flutter_test.dart';
import 'package:meet_my_app_seller/services/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('AuthService.describe', () {
    test('expired email link (error_code in URL lands in statusCode)', () {
      const error = AuthException('Email link is invalid or has expired',
          statusCode: 'otp_expired', code: 'access_denied');
      expect(AuthService.describe(error), contains('expired or was already used'));
    });

    test('link opened on another device', () {
      expect(
        AuthService.describe(AuthPKCEGrantCodeExchangeError('No code verifier')),
        contains('same phone'),
      );
    });

    test('link opened in a different browser (no stored code verifier)', () {
      const error = AuthException('Code verifier could not be found in local storage.');
      expect(AuthService.describe(error), contains('same phone'));
    });

    test('rate limit', () {
      const error = AuthException('rate limit', code: 'over_email_send_rate_limit');
      expect(AuthService.describe(error), contains('wait a minute'));
    });

    test('network failure', () {
      expect(
        AuthService.describe(AuthRetryableFetchException(message: 'offline')),
        contains('Check your connection'),
      );
    });

    test('unknown non-auth error gets a generic message', () {
      expect(AuthService.describe(StateError('x')), 'Something went wrong. Please try again.');
    });
  });

  test('mobile redirect URL is the fixed app scheme', () {
    expect(AuthService.mobileRedirectUrl, 'io.meetmyproduct.seller://login-callback');
    expect(AuthService.redirectUrl, AuthService.mobileRedirectUrl);
  });
}
