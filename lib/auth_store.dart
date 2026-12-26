import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'auth_session.dart';

abstract interface class AuthStore {
  Future<AuthSession?> load();

  Future<void> save(AuthSession session);

  Future<void> clear();
}

class SecureAuthStore implements AuthStore {
  SecureAuthStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _storageKey = 'wastekmc_auth_session';

  final FlutterSecureStorage _storage;

  @override
  Future<AuthSession?> load() async {
    final value = await _storage.read(key: _storageKey);
    if (value == null) return null;
    return AuthSession.fromStorageJson(value);
  }

  @override
  Future<void> save(AuthSession session) {
    return _storage.write(key: _storageKey, value: session.toStorageJson());
  }

  @override
  Future<void> clear() {
    return _storage.delete(key: _storageKey);
  }
}
