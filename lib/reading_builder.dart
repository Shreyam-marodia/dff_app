import 'ble_service.dart';
import 'gps_service.dart';
import 'reading_payload.dart';
import 'stop_list.dart';

ReadingPayload buildReadingPayload({
  required WasteKmcBleSnapshot snapshot,
  required GpsPosition gps,
  required StopEntry stop,
  required int timestamp,
  String? deviceId,
}) {
  final dryWeight = snapshot.dryWeightGrams;
  final wetWeight = snapshot.wetWeightGrams;
  final dryStatus = snapshot.dryStatus;
  final wetStatus = snapshot.wetStatus;
  final gasRaw = snapshot.gasRaw;
  if (dryWeight == null ||
      wetWeight == null ||
      dryStatus == null ||
      wetStatus == null ||
      gasRaw == null) {
    throw StateError('BLE reading values are incomplete');
  }
  return ReadingPayload(
    deviceId: deviceId ?? snapshot.deviceId,
    ts: timestamp,
    lat: gps.lat,
    lon: gps.lon,
    dryWeightKg: dryWeight / 1000.0,
    dryStatus: dryStatus.raw,
    wetWeightKg: wetWeight / 1000.0,
    wetStatus: wetStatus.raw,
    gasRaw: List<int>.from(gasRaw),
    mixed: snapshot.mixed,
    stopId: stop.stopId,
    gpsAccuracyM: gps.accuracyM,
  );
}
