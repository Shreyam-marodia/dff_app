import 'package:ddf_app/ble_decoders.dart';
import 'package:ddf_app/ble_service.dart';
import 'package:ddf_app/gps_service.dart';
import 'package:ddf_app/reading_builder.dart';
import 'package:ddf_app/stop_list.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reading builder converts grams and combines all fields', () {
    const snapshot = WasteKmcBleSnapshot(
      deviceId: '1CDBD443ED20',
      firmwareRevision: '0.1.0',
      dryWeightGrams: 182336,
      wetWeightGrams: 10500,
      dryStatus: SensorStatus(
        raw: 0,
        sensorFault: false,
        driftDetected: false,
        outOfSafeRange: false,
        overload: false,
      ),
      wetStatus: SensorStatus(
        raw: 3,
        sensorFault: true,
        driftDetected: true,
        outOfSafeRange: false,
        overload: false,
      ),
      gasRaw: [1, 2, 3],
      mixed: true,
    );
    const gps = GpsPosition(
      lat: 12.34,
      lon: 56.78,
      accuracyM: 4.2,
      isMocked: false,
    );
    const stop = StopEntry(
      stopId: 'stop-1',
      lat: 12.34,
      lon: 56.78,
      radiusM: 50,
      status: StopStatus.pending,
    );

    final payload = buildReadingPayload(
      snapshot: snapshot,
      gps: gps,
      stop: stop,
      timestamp: 1760000000,
    );

    expect(payload.deviceId, '1CDBD443ED20');
    expect(payload.ts, 1760000000);
    expect(payload.dryWeightKg, 182.336);
    expect(payload.wetWeightKg, 10.5);
    expect(payload.dryStatus, 0);
    expect(payload.wetStatus, 3);
    expect(payload.gasRaw, [1, 2, 3]);
    expect(payload.mixed, isTrue);
    expect(payload.stopId, 'stop-1');
    expect(payload.gpsAccuracyM, 4.2);
  });
}
