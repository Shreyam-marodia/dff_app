import 'package:ddf_app/auth_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('auth session round-trips tokens and expiry', () {
    const session = AuthSession(
      accessToken: 'access',
      refreshToken: 'refresh',
      expiresAt: 4102444800,
    );
    final restored = AuthSession.fromStorageJson(session.toStorageJson());
    expect(restored.accessToken, 'access');
    expect(restored.refreshToken, 'refresh');
    expect(restored.expiresAt, 4102444800);
  });

  test('auth session derives expiry from expires_in', () {
    final session = AuthSession.fromJson({
      'access_token': 'access',
      'refresh_token': 'refresh',
      'expires_in': 3600,
    });
    expect(session.expiresAt, greaterThan(0));
  });
}
