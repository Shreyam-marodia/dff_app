import 'package:ddf_app/gps_service.dart';
import 'package:ddf_app/reading_readiness.dart';
import 'package:ddf_app/stop_list.dart';
import 'package:flutter_test/flutter_test.dart';

const stop = StopEntry(
  stopId: 'stop-1',
  lat: 12.34,
  lon: 56.78,
  radiusM: 50,
  status: StopStatus.pending,
);

const gps = GpsPosition(lat: 12.34, lon: 56.78, accuracyM: 5, isMocked: false);

void main() {
  test('reading is ready inside radius with BLE and GPS', () {
    final result = evaluateReadingReadiness(
      bleConnected: true,
      gps: gps,
      stop: stop,
    );
    expect(result.isReady, isTrue);
    expect(result.distanceM, lessThan(1));
  });

  test('reading is disabled for disconnected BLE', () {
    final result = evaluateReadingReadiness(
      bleConnected: false,
      gps: gps,
      stop: stop,
    );
    expect(result.isReady, isFalse);
    expect(result.reason, contains('BLE'));
  });

  test('reading is disabled outside stop radius', () {
    const farGps = GpsPosition(
      lat: 12.35,
      lon: 56.79,
      accuracyM: 5,
      isMocked: false,
    );
    final result = evaluateReadingReadiness(
      bleConnected: true,
      gps: farGps,
      stop: stop,
    );
    expect(result.isReady, isFalse);
    expect(result.reason, contains('from stop'));
  });

  test('GPS accuracy can bring a just-outside reading inside the radius', () {
    const uncertainGps = GpsPosition(
      lat: 12.34045,
      lon: 56.78,
      accuracyM: 50,
      isMocked: false,
    );
    final result = evaluateReadingReadiness(
      bleConnected: true,
      gps: uncertainGps,
      stop: stop,
    );
    expect(result.isReady, isTrue);
  });

  test('GPS accuracy above 50 m is rejected', () {
    const weakGps = GpsPosition(
      lat: 12.34,
      lon: 56.78,
      accuracyM: 50.1,
      isMocked: false,
    );
    final result = evaluateReadingReadiness(
      bleConnected: true,
      gps: weakGps,
      stop: stop,
    );
    expect(result.isReady, isFalse);
    expect(result.reason, contains('GPS too weak'));
  });

  test('reading is disabled for a completed stop', () {
    const completed = StopEntry(
      stopId: 'stop-1',
      lat: 12.34,
      lon: 56.78,
      radiusM: 50,
      status: StopStatus.done,
    );
    final result = evaluateReadingReadiness(
      bleConnected: true,
      gps: gps,
      stop: completed,
    );
    expect(result.isReady, isFalse);
    expect(result.reason, contains('done'));
  });
}
