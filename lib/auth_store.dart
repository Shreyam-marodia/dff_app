import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/foundation.dart';

import 'auth_session.dart';

abstract interface class AuthStore {
  Future<AuthSession?> load();

  Future<void> save(AuthSession session);

  Future<void> clear();
}

class SecureAuthStore implements AuthStore {
  SecureAuthStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage(
        aOptions: AndroidOptions(
          resetOnError: false,
          keyCipherAlgorithm: KeyCipherAlgorithm.RSA_ECB_OAEPwithSHA_256andMGF1Padding,
          storageCipherAlgorithm: StorageCipherAlgorithm.AES_GCM_NoPadding,
        ),
      );

  static const String _storageKey = 'wastekmc_auth_session';

  final FlutterSecureStorage _storage;

  @override
  Future<AuthSession?> load() async {
    try {
      final value = await _storage.read(key: _storageKey);
      if (value == null) return null;
      return AuthSession.fromStorageJson(value);
    } catch (error) {
      debugPrint('session storage read failed: $error');
      rethrow;
    }
  }

  @override
  Future<void> save(AuthSession session) {
    return _storage.write(key: _storageKey, value: session.toStorageJson());
  }

  @override
  Future<void> clear() {
    debugPrint('session cleared: explicit server rejection');
    return _storage.delete(key: _storageKey);
  }
}
