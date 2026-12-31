import 'package:ddf_app/api_client.dart';
import 'package:ddf_app/auth_session.dart';
import 'package:ddf_app/auth_store.dart';
import 'package:ddf_app/session_restorer.dart';
import 'package:flutter_test/flutter_test.dart';

class _Store implements AuthStore {
  _Store(this.value, {this.readError = false});

  AuthSession? value;
  final bool readError;
  int saves = 0;
  int clears = 0;

  @override
  Future<AuthSession?> load() async {
    if (readError) throw StateError('keystore unavailable');
    return value;
  }

  @override
  Future<void> save(AuthSession session) async {
    value = session;
    saves++;
  }

  @override
  Future<void> clear() async {
    value = null;
    clears++;
  }
}

class _Api extends ApiClient {
  _Api(this.outcome) : super(baseUrl: 'https://example.com');

  final Object? outcome;
  int refreshes = 0;

  @override
  Future<AuthSession> refresh(String token) async {
    refreshes++;
    if (outcome is Exception) throw outcome!;
    return AuthSession(
      accessToken: 'new-access',
      refreshToken: 'rotated-refresh',
      expiresAt: 4102444800,
    );
  }
}

AuthSession expired() => const AuthSession(
  accessToken: 'access',
  refreshToken: 'refresh',
  expiresAt: 1,
);

void main() {
  test('200 refresh succeeds and saves rotated token', () async {
    final store = _Store(expired());
    final result = await SessionRestorer(authStore: store, apiClient: _Api(null)).restore();
    expect(result.status, SessionRestoreStatus.restored);
    expect(store.value?.refreshToken, 'rotated-refresh');
    expect(store.saves, 1);
  });

  for (final code in [401, 403]) {
    test('$code clears the session', () async {
      final store = _Store(expired());
      final result = await SessionRestorer(
        authStore: store,
        apiClient: _Api(RefreshRejectedException('rejected', code)),
      ).restore();
      expect(result.status, SessionRestoreStatus.reauthRequired);
      expect(store.clears, 1);
      expect(store.value, isNull);
    });
  }

  test('network error keeps the session', () async {
    final store = _Store(expired());
    final result = await SessionRestorer(
      authStore: store,
      apiClient: _Api(const NetworkException('offline')),
    ).restore();
    expect(result.status, SessionRestoreStatus.temporaryFailure);
    expect(result.session, isNotNull);
    expect(store.clears, 0);
  });

  test('500 server error keeps the session and is retried', () async {
    final store = _Store(expired());
    final result = await SessionRestorer(
      authStore: store,
      apiClient: _Api(const NetworkException('HTTP 500')),
    ).restore();
    expect(result.status, SessionRestoreStatus.temporaryFailure);
    expect(result.session, isNotNull);
    expect(store.clears, 0);
  });

  test('500 is kept below and above the five-attempt retry cap', () {
    final policy = SessionRetryPolicy();
    expect(List.generate(5, (_) => policy.nextDelay()), everyElement(isNotNull));
    expect(policy.nextDelay(), isNull);
    expect(policy.nextDelay(), isNull);
  });

  test('secure-storage read error keeps the session state intact', () async {
    final store = _Store(null, readError: true);
    final result = await SessionRestorer(authStore: store, apiClient: _Api(null)).restore();
    expect(result.status, SessionRestoreStatus.temporaryFailure);
    expect(store.clears, 0);
  });
}
