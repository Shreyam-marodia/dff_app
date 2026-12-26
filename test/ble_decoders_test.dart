import 'package:ddf_app/ble_decoders.dart';
import 'package:ddf_app/ble_state_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('decodeWeight reads signed little-endian grams', () {
    expect(decodeWeight([0x40, 0xc8, 0x02, 0x00]), 182336);
    expect(decodeWeight([0xff, 0xff, 0xff, 0xff]), -1);
  });

  test('decodeSensorStatus expands the four defined bits', () {
    final status = decodeSensorStatus([0x0d]);
    expect(status.sensorFault, isTrue);
    expect(status.driftDetected, isFalse);
    expect(status.outOfSafeRange, isTrue);
    expect(status.overload, isTrue);
  });

  test('decodeGasComposition reads 1 to 8 little-endian channels', () {
    expect(decodeGasComposition([0x34, 0x12]), [0x1234]);
    expect(decodeGasComposition([0x01, 0x00, 0x02, 0x00, 0x03, 0x00]), [
      1,
      2,
      3,
    ]);
  });

  test('decodeMixAlert accepts only 0 and 1', () {
    expect(decodeMixAlert([0]), isFalse);
    expect(decodeMixAlert([1]), isTrue);
    expect(() => decodeMixAlert([2]), throwsFormatException);
  });

  test('decodeSortDone reads uint16 little-endian', () {
    expect(decodeSortDone([0xff, 0xff]), 65535);
  });

  test('decodeDeviceStatus reads flags and battery millivolts', () {
    final status = decodeDeviceStatus([0x05, 0x20, 0x0c]);
    expect(status.lowBattery, isTrue);
    expect(status.emergency, isFalse);
    expect(status.externalDc, isTrue);
    expect(status.batteryMv, 3104);
  });

  test('decodeSerialNumber requires 12 uppercase hex chars', () {
    expect(
      decodeSerialNumber([
        0x31,
        0x43,
        0x44,
        0x42,
        0x44,
        0x34,
        0x34,
        0x33,
        0x45,
        0x44,
        0x32,
        0x30,
      ]),
      '1CDBD443ED20',
    );
    expect(() => decodeSerialNumber([0x31, 0x32]), throwsFormatException);
  });

  test('invalid byte lengths throw FormatException', () {
    expect(() => decodeWeight([0]), throwsFormatException);
    expect(() => decodeGasComposition([0]), throwsFormatException);
    expect(() => decodeDeviceStatus([0, 0]), throwsFormatException);
  });

  test('missed sort counter change clears a persisted mix alert', () {
    expect(didSortDoneChange(10, 11), isTrue);
    expect(didSortDoneChange(65535, 0), isTrue);
    expect(didSortDoneChange(10, 10), isFalse);
    expect(didSortDoneChange(null, 10), isFalse);
    expect(
      shouldShowInitialMixAlert(mixed: true, sortChangedSincePersisted: true),
      isFalse,
    );
    expect(
      shouldShowInitialMixAlert(mixed: true, sortChangedSincePersisted: false),
      isTrue,
    );
  });
}
