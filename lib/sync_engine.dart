import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'database_helper.dart';

class SyncEngine {
  // TODO: replace with your real deployed backend URL.
  static const String _apiUrl = 'https://dff-smart-dustbin.onrender.com/api/logs';

  /// Number of logs still waiting to be synced. Listen to this from the UI
  /// with a ValueListenableBuilder to show a live pending count.
  final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);

  /// True while a sync pass is in progress.
  final ValueNotifier<bool> isSyncing = ValueNotifier<bool>(false);

  StreamSubscription<List<ConnectivityResult>>? _sub;

  void startListening() {
    // BUG FIX: onConnectivityChanged only fires on a *change*. If the app is
    // launched while already online, nothing would ever trigger a sync.
    // So we explicitly check current connectivity once at startup too.
    refreshPendingCount();
    Connectivity().checkConnectivity().then((results) {
      if (results.contains(ConnectivityResult.mobile) ||
          results.contains(ConnectivityResult.wifi)) {
        _syncData();
      }
    });

    _sub = Connectivity().onConnectivityChanged.listen((results) {
      if (results.contains(ConnectivityResult.mobile) ||
          results.contains(ConnectivityResult.wifi)) {
        _syncData();
      }
    });
  }

  void dispose() {
    _sub?.cancel();
  }

  Future<void> refreshPendingCount() async {
    final logs = await DatabaseHelper.instance.getUnsyncedLogs();
    pendingCount.value = logs.length;
  }

  /// Manually trigger a sync, e.g. from a "Sync Now" button.
  Future<void> syncNow() => _syncData();

  Future<void> _syncData() async {
    // BUG FIX: guard against overlapping sync passes if connectivity flaps
    // quickly or the user mashes "Sync Now" while one is already running.
    if (isSyncing.value) return;
    isSyncing.value = true;

    try {
      final unsyncedLogs = await DatabaseHelper.instance.getUnsyncedLogs();
      pendingCount.value = unsyncedLogs.length;

      if (unsyncedLogs.isEmpty) return;

      final apiUrl = Uri.parse(_apiUrl);

      for (var log in unsyncedLogs) {
        try {
          final response = await http
              .post(
                apiUrl,
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode(unsyncedLogs.map((log) => {
                  'weight': log['weight'],
                  'latitude': log['lat'],
                  'longitude': log['lng'],
                  'timestamp': log['timestamp'],
                }).toList()),
              )
              .timeout(const Duration(seconds: 10));

          if (response.statusCode == 200 || response.statusCode == 201) {
            // Success! Mark as synced in local SQLite so we don't send it again.
            await DatabaseHelper.instance.markAsSynced(log['id']);
            pendingCount.value = pendingCount.value > 0 ? pendingCount.value - 1 : 0;
          } else {
            debugPrint('Sync failed for log ${log['id']}: HTTP ${response.statusCode}');
          }
        } catch (e) {
          // Network failed mid-sync. It remains is_synced = 0, will try again later.
          debugPrint('Sync failed for log ${log['id']}: $e');
        }
      }
    } finally {
      isSyncing.value = false;
    }
  }
}
