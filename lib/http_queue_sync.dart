import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'auth_session.dart';
import 'auth_store.dart';
import 'reading_queue.dart';

class HttpQueueSync {
  HttpQueueSync({
    required ReadingQueue queue,
    required ApiClient apiClient,
    required AuthStore authStore,
  }) : _queue = queue,
       _apiClient = apiClient,
       _authStore = authStore;

  final ReadingQueue _queue;
  final ApiClient _apiClient;
  final AuthStore _authStore;

  final ValueNotifier<bool> isSyncing = ValueNotifier(false);
  final ValueNotifier<int> pendingCount = ValueNotifier(0);
  final ValueNotifier<int> rejectedCount = ValueNotifier(0);
  final ValueNotifier<String?> lastError = ValueNotifier(null);

  Future<void> syncPending() async {
    if (isSyncing.value) return;
    isSyncing.value = true;
    lastError.value = null;
    try {
      final pending = await _queue.pending();
      pendingCount.value = pending.length;
      rejectedCount.value = (await _queue.rejected()).length;

      for (final reading in pending) {
        try {
          var session = await _session();
          try {
            await _apiClient.postReading(session, reading.payload);
          } on UnauthorizedException {
            session = await _refreshSession();
            await _apiClient.postReading(session, reading.payload);
          }
          await _queue.acknowledge(reading.id);
        } on ValidationException catch (error) {
          await _queue.markRejected(reading.id, error.message);
          lastError.value = error.message;
          pendingCount.value = (await _queue.pending()).length;
          rejectedCount.value = (await _queue.rejected()).length;
          rethrow;
        } on NetworkException catch (error) {
          lastError.value = error.message;
          rethrow;
        }
      }
      pendingCount.value = (await _queue.pending()).length;
      rejectedCount.value = (await _queue.rejected()).length;
    } catch (error) {
      lastError.value = error.toString();
      rethrow;
    } finally {
      isSyncing.value = false;
    }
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
    isSyncing.dispose();
    pendingCount.dispose();
    rejectedCount.dispose();
    lastError.dispose();
  }
}
