import 'package:flutter/services.dart';

import 'gps_service.dart';
import 'route_service.dart';

enum NativeNavigationStatus { success, cancelled, failed }

class NativeNavigationResult {
  const NativeNavigationResult._(this.status, {this.code, this.message});

  const NativeNavigationResult.success()
    : this._(NativeNavigationStatus.success, code: 'COMPLETED');
  const NativeNavigationResult.cancelled()
    : this._(NativeNavigationStatus.cancelled, code: 'CANCELLED');
  const NativeNavigationResult.failed(String code, String message)
    : this._(NativeNavigationStatus.failed, code: code, message: message);

  final NativeNavigationStatus status;
  final String? code;
  final String? message;

  bool get isSuccess => status == NativeNavigationStatus.success;
  bool get isCancelled => status == NativeNavigationStatus.cancelled;
}

class NativeNavigationService {
  NativeNavigationService({
    MethodChannel? channel,
    GpsService? gpsService,
    this.timeout = const Duration(seconds: 60),
  }) : _channel = channel ?? const MethodChannel('wastekmc/navigation'),
       _gpsService = gpsService ?? GpsService();

  final MethodChannel _channel;
  final GpsService _gpsService;
  final Duration timeout;

  static const _defaultStyleUrl =
      'https://tiles.openfreemap.org/styles/liberty';
  static const _defaultRoutingBaseUrl = String.fromEnvironment(
    'WASTE_KMC_ROUTING_BASE_URL',
    defaultValue: 'https://valhalla1.openstreetmap.de',
  );

  Future<NativeNavigationResult> start({
    required String stopId,
    required double destLat,
    required double destLon,
    String? regionKey,
  }) async {
    final gps = await _gpsService.getCurrentPosition();
    final raw = await _channel
        .invokeMethod<Object?>('startTurnByTurnNavigation', <String, Object?>{
          'stopId': stopId,
          'regionKey': regionKey,
          'originLat': gps.lat,
          'originLon': gps.lon,
          'originSpeedMps': gps.speedMps,
          'destLat': destLat,
          'destLon': destLon,
          'styleUrl': _defaultStyleUrl,
          'routingBaseUrl': _defaultRoutingBaseUrl,
        })
        .timeout(timeout);
    if (raw is! Map) {
      return const NativeNavigationResult.failed(
        'ERROR',
        'Navigation returned no result',
      );
    }
    final status = raw['status']?.toString();
    if (status == 'success') return const NativeNavigationResult.success();
    if (status == 'cancelled') return const NativeNavigationResult.cancelled();
    return NativeNavigationResult.failed(
      raw['code']?.toString() ?? 'ERROR',
      raw['message']?.toString() ?? 'Navigation failed',
    );
  }
}

enum GoogleMapsLaunchStatus { launched, fallback }

class GoogleMapsLaunchResult {
  const GoogleMapsLaunchResult(this.status);

  final GoogleMapsLaunchStatus status;
}

extension GoogleMapsNavigation on NativeNavigationService {
  Future<GoogleMapsLaunchResult> launchGoogleMaps({
    required double lat,
    required double lon,
  }) async {
    final raw = await _channel.invokeMethod<Object?>('launchGoogleMaps', {
      'lat': lat,
      'lon': lon,
    });
    final status = raw is Map ? raw['status']?.toString() : null;
    return GoogleMapsLaunchResult(
      status == 'fallback'
          ? GoogleMapsLaunchStatus.fallback
          : GoogleMapsLaunchStatus.launched,
    );
  }

  Future<void> prepareOfflineRoute({
    required RouteBounds bounds,
    required String styleUrl,
    required String regionKey,
    required String stopId,
    required String geometryHash,
  }) async {
    await _channel.invokeMethod<Object?>('prepareOfflineRoute', {
      'minLat': bounds.minLat,
      'minLon': bounds.minLon,
      'maxLat': bounds.maxLat,
      'maxLon': bounds.maxLon,
      'styleUrl': styleUrl,
      'regionKey': regionKey,
      'stopId': stopId,
      'geometryHash': geometryHash,
    });
  }

  Future<void> clearOfflineRoute({String reason = 'unspecified'}) async {
    await _channel.invokeMethod<Object?>('clearOfflineRoute', {'reason': reason});
  }
}
