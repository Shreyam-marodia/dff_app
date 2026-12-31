import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'auth_session.dart';
import 'auth_store.dart';
import 'stop_list.dart';

class HttpsStopSync {
  HttpsStopSync({
    required ApiClient apiClient,
    required AuthStore authStore,
    required StopListStore store,
  }) : _apiClient = apiClient,
       _authStore = authStore,
       _store = store;

  final ApiClient _apiClient;
  final AuthStore _authStore;
  final StopListStore _store;

  final ValueNotifier<StopListPayload?> latest = ValueNotifier(null);
  final ValueNotifier<String?> lastError = ValueNotifier(null);

  String? _deviceId;

  Future<void> start(String deviceId) async {
    _deviceId = deviceId;
    final today = DateTime.now().toUtc().toIso8601String().substring(0, 10);
    latest.value = await _store.load(deviceId, today);
    try {
      await refresh();
    } catch (_) {
      // Keep the cached list and surface the error through lastError.
    }
  }

  Future<void> refresh() async {
    final deviceId = _deviceId;
    if (deviceId == null) {
      throw StateError('Truck is not connected');
    }
    try {
      var session = await _session();
      try {
        final payload = await _apiClient.getStops(session);
        await _store.save(deviceId, payload);
        latest.value = payload;
      } on UnauthorizedException {
        session = await _refreshSession();
        final payload = await _apiClient.getStops(session);
        await _store.save(deviceId, payload);
        latest.value = payload;
      }
      lastError.value = null;
    } catch (error) {
      lastError.value = error.toString();
      rethrow;
    }
  }

  Future<void> markDone(String date, String stopId) async {
    final deviceId = _deviceId;
    if (deviceId == null) {
      throw StateError('Truck is not connected');
    }
    await _store.markDone(deviceId, date, stopId);
    latest.value = await _store.load(deviceId, date);
  }

  Future<AuthSession> _session() async {
    final session = await _authStore.load();
    if (session == null) {
      throw const UnauthorizedException('Please log in');
    }
    if (session.isExpired) {
      return _refreshSession();
    }
    return session;
  }

  Future<AuthSession> _refreshSession() async {
    final current = await _authStore.load();
    if (current == null) {
      throw const UnauthorizedException('Please log in');
    }
    try {
      final refreshed = await _apiClient.refresh(current.refreshToken);
      await _authStore.save(refreshed);
      return refreshed;
    } on RefreshRejectedException {
      await _authStore.clear();
      rethrow;
    } catch (_) {
      rethrow;
    }
  }

  Future<void> dispose() async {
    latest.dispose();
    lastError.dispose();
  }
}
