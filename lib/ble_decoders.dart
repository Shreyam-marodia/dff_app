import 'dart:convert';
import 'dart:typed_data';

class SensorStatus {
  const SensorStatus({
    required this.raw,
    required this.sensorFault,
    required this.driftDetected,
    required this.outOfSafeRange,
    required this.overload,
    required this.tared,
    required this.calibrationRequired,
  });

  final int raw;
  final bool sensorFault;
  final bool driftDetected;
  final bool outOfSafeRange;
  final bool overload;
  final bool tared;
  final bool calibrationRequired;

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
    tared: raw & 0x10 == 0,
    calibrationRequired: raw & 0x20 != 0,
  );
}

enum CommandState {
  idle,
  busy,
  accepted,
  done,
  unstable,
  sensorFault,
  state6,
  state7,
  state8,
  state9,
  binNotEmpty,
}

CommandState decodeCommandState(List<int> bytes) {
  _requireLength(bytes, 1, 'command state');
  if (bytes.single > 10) {
    throw FormatException('Unknown command state ${bytes.single}');
  }
  return CommandState.values[bytes.single];
}

String commandStateLabel(CommandState state) {
  switch (state) {
    case CommandState.idle:
      return 'Idle';
    case CommandState.busy:
      return 'Busy';
    case CommandState.accepted:
      return 'Accepted';
    case CommandState.done:
      return 'Done';
    case CommandState.unstable:
      return 'Unstable';
    case CommandState.sensorFault:
      return 'Sensor fault';
    case CommandState.state6:
      return 'State 6';
    case CommandState.state7:
      return 'State 7';
    case CommandState.state8:
      return 'State 8';
    case CommandState.state9:
      return 'State 9';
    case CommandState.binNotEmpty:
      return 'Bin not empty';
  }
}

class CalibrateStatus {
  const CalibrateStatus({
    required this.state,
    required this.pointCount,
    required this.scale,
    required this.rmsResidualGrams,
  });

  final CommandState state;
  final int pointCount;
  final double scale;
  final double rmsResidualGrams;
}

CalibrateStatus decodeCalibrateStatus(List<int> bytes) {
  _requireLength(bytes, 10, 'calibrate status');
  final data = ByteData.sublistView(Uint8List.fromList(bytes));
  return CalibrateStatus(
    state: decodeCommandState(bytes.sublist(0, 1)),
    pointCount: bytes[1],
    scale: data.getFloat32(2, Endian.little),
    rmsResidualGrams: data.getFloat32(6, Endian.little),
  );
}

List<int> encodeTareCommand({required bool force}) => [force ? 0x02 : 0x01];

List<int> encodeCalibrateCommand(int opcode, [int? massGrams]) {
  if (opcode < 1 || opcode > 5) {
    throw ArgumentError.value(opcode, 'opcode', 'must be between 1 and 5');
  }
  if (opcode == 1 || opcode == 2) {
    if (massGrams == null || massGrams <= 0) {
      throw ArgumentError.value(
        massGrams,
        'massGrams',
        'must be greater than 0',
      );
    }
    final data = ByteData(5)..setUint32(1, massGrams, Endian.little);
    return data.buffer.asUint8List().toList()..[0] = opcode;
  }
  return [opcode];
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
