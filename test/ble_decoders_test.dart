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

  test('decodes sensor tare and calibration bits', () {
    final status = decodeSensorStatus([0x20]);
    expect(status.tared, isTrue);
    expect(status.calibrationRequired, isTrue);
  });

  test('decodes command states and calibrate status', () {
    expect(decodeCommandState([3]), CommandState.done);
    final bytes = [3, 2, 0, 0, 128, 63, 0, 0, 0, 0];
    final status = decodeCalibrateStatus(bytes);
    expect(status.state, CommandState.done);
    expect(status.pointCount, 2);
    expect(status.scale, 1.0);
  });

  test('encodes tare and calibration commands little endian', () {
    expect(encodeTareCommand(force: false), [0x01]);
    expect(encodeTareCommand(force: true), [0x02]);
    expect(encodeCalibrateCommand(1, 0x0002c840), [
      0x01,
      0x40,
      0xc8,
      0x02,
      0x00,
    ]);
    expect(encodeCalibrateCommand(2, 500), [0x02, 0xf4, 0x01, 0x00, 0x00]);
    expect(encodeCalibrateCommand(3), [0x03]);
    expect(encodeCalibrateCommand(4), [0x04]);
    expect(encodeCalibrateCommand(5), [0x05]);
  });
}
