import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'package:ddf_app/gps_service.dart';
import 'package:ddf_app/native_navigation_service.dart';

class _Provider implements LocationProvider {
  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition() async => Position(
    longitude: 88.3639,
    latitude: 22.5726,
    timestamp: DateTime.now(),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 1,
    heading: 0,
    headingAccuracy: 1,
    speed: 0,
    speedAccuracy: 1,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channelName = 'wastekmc/navigation';
  final channel = MethodChannel(channelName);
  final gps = GpsService(provider: _Provider());

  tearDown(() => channel.setMockMethodCallHandler(null));

  test('returns success', () async {
    channel.setMockMethodCallHandler((call) async {
      expect(call.method, 'startTurnByTurnNavigation');
      expect((call.arguments as Map)['routingBaseUrl'], contains('/'));
      return <String, Object>{'status': 'success', 'code': 'COMPLETED'};
    });
    final result = await NativeNavigationService(
      channel: channel,
      gpsService: gps,
    ).start(stopId: 'stop-1', destLat: 22.574, destLon: 88.365);
    expect(result.status, NativeNavigationStatus.success);
  });

  test('returns cancelled', () async {
    channel.setMockMethodCallHandler(
      (_) async => <String, Object>{'status': 'cancelled', 'code': 'CANCELLED'},
    );
    final result = await NativeNavigationService(
      channel: channel,
      gpsService: gps,
    ).start(stopId: 'stop-1', destLat: 22.574, destLon: 88.365);
    expect(result.status, NativeNavigationStatus.cancelled);
  });

  test('returns structured native error', () async {
    channel.setMockMethodCallHandler(
      (_) async => <String, Object>{
        'status': 'error',
        'code': 'NETWORK',
        'message': 'Routing server unavailable',
      },
    );
    final result = await NativeNavigationService(
      channel: channel,
      gpsService: gps,
    ).start(stopId: 'stop-1', destLat: 22.574, destLon: 88.365);
    expect(result.status, NativeNavigationStatus.failed);
    expect(result.code, 'NETWORK');
    expect(result.message, 'Routing server unavailable');
  });

  test('times out if native Activity never returns', () async {
    channel.setMockMethodCallHandler((_) => Completer<Object?>().future);
    await expectLater(
      NativeNavigationService(
        channel: channel,
        gpsService: gps,
        timeout: const Duration(milliseconds: 10),
      ).start(stopId: 'stop-1', destLat: 22.574, destLon: 88.365),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('reports Google Maps app fallback from native bridge', () async {
    channel.setMockMethodCallHandler((call) async {
      expect(call.method, 'launchGoogleMaps');
      expect((call.arguments as Map)['lat'], 22.574);
      return <String, Object>{'status': 'fallback'};
    });
    final result = await NativeNavigationService(
      channel: channel,
      gpsService: gps,
    ).launchGoogleMaps(lat: 22.574, lon: 88.365);
    expect(result.status, GoogleMapsLaunchStatus.fallback);
  });
}
