import 'dart:convert';
import 'dart:typed_data';

class SensorStatus {
  const SensorStatus({
    required this.raw,
    required this.sensorFault,
    required this.driftDetected,
    required this.outOfSafeRange,
    required this.overload,
  });

  final int raw;
  final bool sensorFault;
  final bool driftDetected;
  final bool outOfSafeRange;
  final bool overload;

  bool get isOk => raw == 0;
}

class DeviceStatus {
  const DeviceStatus({required this.rawFlags, required this.batteryMv});

  final int rawFlags;
  final int batteryMv;

  bool get lowBattery => rawFlags & 0x01 != 0;
  bool get emergency => rawFlags & 0x02 != 0;
  bool get externalDc => rawFlags & 0x04 != 0;
}

int decodeWeight(List<int> bytes) {
  _requireLength(bytes, 4, 'weight');
  return ByteData.sublistView(
    Uint8List.fromList(bytes),
  ).getInt32(0, Endian.little);
}

SensorStatus decodeSensorStatus(List<int> bytes) {
  _requireLength(bytes, 1, 'sensor status');
  final raw = bytes.single;
  return SensorStatus(
    raw: raw,
    sensorFault: raw & 0x01 != 0,
    driftDetected: raw & 0x02 != 0,
    outOfSafeRange: raw & 0x04 != 0,
    overload: raw & 0x08 != 0,
  );
}

List<int> decodeGasComposition(List<int> bytes) {
  if (bytes.length < 2 || bytes.length > 16 || bytes.length.isOdd) {
    throw FormatException(
      'Gas composition must contain 2 to 16 bytes with an even length',
    );
  }
  final data = ByteData.sublistView(Uint8List.fromList(bytes));
  return List<int>.generate(
    bytes.length ~/ 2,
    (index) => data.getUint16(index * 2, Endian.little),
  );
}

bool decodeMixAlert(List<int> bytes) {
  _requireLength(bytes, 1, 'mix alert');
  if (bytes.single != 0 && bytes.single != 1) {
    throw FormatException('Mix alert must be 0 or 1');
  }
  return bytes.single == 1;
}

int decodeSortDone(List<int> bytes) {
  _requireLength(bytes, 2, 'sort done');
  return ByteData.sublistView(
    Uint8List.fromList(bytes),
  ).getUint16(0, Endian.little);
}

DeviceStatus decodeDeviceStatus(List<int> bytes) {
  _requireLength(bytes, 3, 'device status');
  final data = ByteData.sublistView(Uint8List.fromList(bytes));
  return DeviceStatus(
    rawFlags: bytes.first,
    batteryMv: data.getUint16(1, Endian.little),
  );
}

String decodeSerialNumber(List<int> bytes) {
  final value = _decodeUtf8(bytes, 'serial number').trim();
  if (!RegExp(r'^[0-9A-F]{12}$').hasMatch(value)) {
    throw FormatException(
      'Serial number must be 12 uppercase hexadecimal chars',
    );
  }
  return value;
}

String decodeFirmwareRevision(List<int> bytes) {
  final value = _decodeUtf8(bytes, 'firmware revision').trim();
  if (value.isEmpty) {
    throw FormatException('Firmware revision must not be empty');
  }
  return value;
}

String _decodeUtf8(List<int> bytes, String fieldName) {
  try {
    return utf8.decode(bytes, allowMalformed: false);
  } on FormatException {
    throw FormatException('$fieldName is not valid UTF-8');
  }
}

void _requireLength(List<int> bytes, int expected, String fieldName) {
  if (bytes.length != expected) {
    throw FormatException(
      '$fieldName must contain $expected bytes, got ${bytes.length}',
    );
  }
}
