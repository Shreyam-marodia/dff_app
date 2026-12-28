import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'auth_store.dart';
import 'ble_service.dart';
import 'gps_service.dart';
import 'http_queue_sync.dart';
import 'https_stop_sync.dart';
import 'reading_builder.dart';
import 'reading_readiness.dart';
import 'reading_queue.dart';
import 'stop_list.dart';

class WasteKmcAppController {
  WasteKmcAppController({
    required ApiClient apiClient,
    required this.authStore,
    required ReadingQueue readingQueue,
    required this.bleClient,
    required this.gpsService,
    required StopListStore stopListStore,
  }) : _apiClient = apiClient,
       _readingQueue = readingQueue,
       httpQueueSync = HttpQueueSync(
         queue: readingQueue,
         apiClient: apiClient,
         authStore: authStore,
       ),
       stopListSync = HttpsStopSync(
         apiClient: apiClient,
         authStore: authStore,
         store: stopListStore,
       );

  final ApiClient _apiClient;
  final AuthStore authStore;
  final ReadingQueue _readingQueue;
  final WasteKmcBleClient bleClient;
  final GpsService gpsService;
  final HttpQueueSync httpQueueSync;
  final HttpsStopSync stopListSync;

  final ValueNotifier<GpsPosition?> gpsPosition = ValueNotifier(null);
  final ValueNotifier<String?> gpsError = ValueNotifier(null);
  final ValueNotifier<String?> bleError = ValueNotifier(null);
  final ValueNotifier<String?> readingError = ValueNotifier(null);
  final ValueNotifier<bool> isTakingReading = ValueNotifier(false);

  Timer? _retryTimer;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  Future<void> start() async {
    if (await authStore.load() != null) {
      await _syncPendingSafely();
    }
    _retryTimer?.cancel();
    _retryTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_syncPendingSafely()),
    );
    final currentConnectivity = await Connectivity().checkConnectivity();
    if (currentConnectivity.contains(ConnectivityResult.mobile) ||
        currentConnectivity.contains(ConnectivityResult.wifi)) {
      await _syncPendingSafely();
    }
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((
      results,
    ) {
      if (results.contains(ConnectivityResult.mobile) ||
          results.contains(ConnectivityResult.wifi)) {
        unawaited(_syncPendingSafely());
      }
    });
  }

  Future<void> login(String username, String password) async {
    final session = await _apiClient.login(username, password);
    await authStore.save(session);
    await startStopList();
    await httpQueueSync.syncPending();
  }

  Future<void> startStopList() async {
    final session = await authStore.load();
    final deviceId = session?.deviceId;
    if (deviceId == null) {
      throw StateError('The signed-in account has no assigned truck ID');
    }
    await stopListSync.start(deviceId);
  }

  Future<void> refreshGps() async {
    try {
      gpsPosition.value = await gpsService.getCurrentPosition();
      gpsError.value = null;
    } catch (error) {
      gpsError.value = error.toString();
      rethrow;
    }
  }

  Future<void> refreshBle() async {
    if (!bleClient.isConnected.value) return;
    try {
      await bleClient.readWeightsAndGas();
      bleError.value = null;
    } catch (error) {
      bleError.value = error.toString();
      rethrow;
    }
  }

  ReadingReadiness readiness(StopEntry? stop) {
    return evaluateReadingReadiness(
      bleConnected: bleClient.isConnected.value,
      gps: gpsPosition.value,
      stop: stop,
    );
  }

  Future<void> takeReading(String date, StopEntry stop) async {
    if (isTakingReading.value) return;
    isTakingReading.value = true;
    readingError.value = null;
    try {
      final readiness = this.readiness(stop);
      if (!readiness.isReady) {
        throw StateError(readiness.reason);
      }
      final snapshot = bleClient.snapshot.value;
      final gps = gpsPosition.value;
      if (snapshot == null || gps == null) {
        throw StateError('BLE or GPS reading is unavailable');
      }
      final session = await authStore.load();
      final accountDeviceId = session?.deviceId;
      if (accountDeviceId == null) {
        throw StateError('The signed-in account has no assigned truck ID');
      }
      final payload = buildReadingPayload(
        snapshot: snapshot,
        gps: gps,
        stop: stop,
        timestamp: DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
        deviceId: accountDeviceId,
      );
      await _readingQueue.enqueue(payload);
      await httpQueueSync.syncPending();
      await stopListSync.markDone(date, stop.stopId);
    } catch (error) {
      readingError.value = error.toString();
      rethrow;
    } finally {
      isTakingReading.value = false;
    }
  }

  Future<void> _syncPendingSafely() async {
    try {
      await httpQueueSync.syncPending();
    } catch (error) {
      httpQueueSync.lastError.value = error.toString();
    }
  }

  Future<void> dispose() async {
    _retryTimer?.cancel();
    await _connectivitySubscription?.cancel();
    await stopListSync.dispose();
    await httpQueueSync.dispose();
    await bleClient.dispose();
    gpsPosition.dispose();
    gpsError.dispose();
    bleError.dispose();
    readingError.dispose();
    isTakingReading.dispose();
  }
}
