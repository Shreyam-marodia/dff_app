import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_decoders.dart';
import 'ble_state_store.dart';
import 'gatt_spec.dart';

class BinNotEmptyException implements Exception {
  BinNotEmptyException(this.bin);

  final String bin;

  @override
  String toString() => '$bin bin is not empty';
}

class WasteKmcBleSnapshot {
  const WasteKmcBleSnapshot({
    required this.deviceId,
    required this.firmwareRevision,
    this.dryWeightGrams,
    this.wetWeightGrams,
    this.dryStatus,
    this.wetStatus,
    this.gasRaw,
    this.mixed = false,
    this.sortDone,
    this.deviceStatus,
  });

  final String deviceId;
  final String firmwareRevision;
  final int? dryWeightGrams;
  final int? wetWeightGrams;
  final SensorStatus? dryStatus;
  final SensorStatus? wetStatus;
  final List<int>? gasRaw;
  final bool mixed;
  final int? sortDone;
  final DeviceStatus? deviceStatus;

  WasteKmcBleSnapshot copyWith({
    int? dryWeightGrams,
    int? wetWeightGrams,
    SensorStatus? dryStatus,
    SensorStatus? wetStatus,
    List<int>? gasRaw,
    bool? mixed,
    int? sortDone,
    DeviceStatus? deviceStatus,
  }) {
    return WasteKmcBleSnapshot(
      deviceId: deviceId,
      firmwareRevision: firmwareRevision,
      dryWeightGrams: dryWeightGrams ?? this.dryWeightGrams,
      wetWeightGrams: wetWeightGrams ?? this.wetWeightGrams,
      dryStatus: dryStatus ?? this.dryStatus,
      wetStatus: wetStatus ?? this.wetStatus,
      gasRaw: gasRaw ?? this.gasRaw,
      mixed: mixed ?? this.mixed,
      sortDone: sortDone ?? this.sortDone,
      deviceStatus: deviceStatus ?? this.deviceStatus,
    );
  }
}

Stream<List<ScanResult>> scanForDevices({
  Duration timeout = const Duration(seconds: 6),
}) {
  FlutterBluePlus.startScan(
    withServices: [WasteKmcGatt.systemServiceUuid],
    timeout: timeout,
  );
  return FlutterBluePlus.scanResults;
}

Future<void> stopScan() => FlutterBluePlus.stopScan();

String formatWasteKmcName(String advertisedName, String remoteId) {
  if (advertisedName.startsWith('WasteKMC-')) {
    return advertisedName;
  }
  final normalized = remoteId.replaceAll(':', '').toUpperCase();
  if (normalized.length < 6) {
    return 'WasteKMC-${normalized.padLeft(6, '0')}';
  }
  return 'WasteKMC-${normalized.substring(normalized.length - 6)}';
}

class WasteKmcBleClient {
  WasteKmcBleClient({BleStateStore? stateStore})
    : _stateStore = stateStore ?? DatabaseBleStateStore();

  final BleStateStore _stateStore;
  final ValueNotifier<bool> isConnected = ValueNotifier(false);
  final ValueNotifier<bool> isMixAlertActive = ValueNotifier(false);
  final ValueNotifier<WasteKmcBleSnapshot?> snapshot = ValueNotifier(null);
  final ValueNotifier<CommandState?> dryTareState = ValueNotifier(null);
  final ValueNotifier<CommandState?> wetTareState = ValueNotifier(null);
  final ValueNotifier<CalibrateStatus?> dryCalibrateStatus = ValueNotifier(
    null,
  );
  final ValueNotifier<CalibrateStatus?> wetCalibrateStatus = ValueNotifier(
    null,
  );

  BluetoothDevice? _device;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  final List<StreamSubscription<List<int>>> _characteristicSubscriptions = [];
  final List<StreamSubscription<List<int>>> _debugCharacteristicSubscriptions =
      [];
  Timer? _reconnectTimer;
  bool _connectInProgress = false;
  bool _disposed = false;
  bool _sortChangedSincePersisted = false;
  int? _sortDoneCounter;
  BlePersistedState? _persistedState;
  final Map<Guid, BluetoothCharacteristic> _characteristics = {};

  static String displayName(ScanResult result) {
    return formatWasteKmcName(
      result.advertisementData.advName,
      result.device.remoteId.toString(),
    );
  }

  Future<void> connect(BluetoothDevice device) async {
    if (_disposed) {
      throw StateError('BLE client has been disposed');
    }
    _device = device;
    await _connectionSubscription?.cancel();
    _connectionSubscription = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected) {
        isConnected.value = false;
        _scheduleReconnect();
      }
    });
    await _connectAndConfigure();
  }

  Future<void> readWeightsAndGas() async {
    await _readCharacteristic(WasteKmcGatt.dryWeightUuid);
    await _readCharacteristic(WasteKmcGatt.wetWeightUuid);
    await _readCharacteristic(WasteKmcGatt.gasCompositionUuid);
  }

  Future<void> disconnect() async {
    _reconnectTimer?.cancel();
    await _device?.disconnect();
    isConnected.value = false;
  }

  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    await _connectionSubscription?.cancel();
    for (final subscription in _characteristicSubscriptions) {
      await subscription.cancel();
    }
    _characteristicSubscriptions.clear();
    await closeCalibrationDebug();
    await _device?.disconnect();
    isConnected.dispose();
    isMixAlertActive.dispose();
    snapshot.dispose();
    dryTareState.dispose();
    wetTareState.dispose();
    dryCalibrateStatus.dispose();
    wetCalibrateStatus.dispose();
  }

  Future<void> _connectAndConfigure() async {
    if (_connectInProgress || _disposed) return;
    final device = _device;
    if (device == null) return;

    _connectInProgress = true;
    _reconnectTimer?.cancel();
    try {
      await device.connect(timeout: const Duration(seconds: 10), mtu: null);
      await device.requestMtu(WasteKmcGatt.requestedMtu);
      await _configure(device);
      isConnected.value = true;
    } catch (error, stackTrace) {
      isConnected.value = false;
      debugPrint('WasteKMC BLE connection failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      _scheduleReconnect();
      rethrow;
    } finally {
      _connectInProgress = false;
    }
  }

  Future<void> _configure(BluetoothDevice device) async {
    await _clearCharacteristicSubscriptions();
    final services = await device.discoverServices();
    final systemService = _findService(
      services,
      WasteKmcGatt.systemServiceUuid,
    );
    final dryService = _findService(services, WasteKmcGatt.dryBinServiceUuid);
    final wetService = _findService(services, WasteKmcGatt.wetBinServiceUuid);
    final inspectionService = _findService(
      services,
      WasteKmcGatt.inspectionServiceUuid,
    );
    final deviceInformationService = _findService(
      services,
      WasteKmcGatt.deviceInformationServiceUuid,
    );

    final serialNumber = _findCharacteristic(
      deviceInformationService,
      WasteKmcGatt.serialNumberUuid,
    );
    final firmwareRevision = _findCharacteristic(
      deviceInformationService,
      WasteKmcGatt.firmwareRevisionUuid,
    );
    final deviceId = decodeSerialNumber(await serialNumber.read());
    final firmware = decodeFirmwareRevision(await firmwareRevision.read());
    snapshot.value = WasteKmcBleSnapshot(
      deviceId: deviceId,
      firmwareRevision: firmware,
    );

    _characteristics
      ..[WasteKmcGatt.dryWeightUuid] = _findCharacteristic(
        dryService,
        WasteKmcGatt.dryWeightUuid,
      )
      ..[WasteKmcGatt.drySensorStatusUuid] = _findCharacteristic(
        dryService,
        WasteKmcGatt.drySensorStatusUuid,
      )
      ..[WasteKmcGatt.dryTareUuid] = _findCharacteristic(
        dryService,
        WasteKmcGatt.dryTareUuid,
      )
      ..[WasteKmcGatt.dryCalibrateUuid] = _findCharacteristic(
        dryService,
        WasteKmcGatt.dryCalibrateUuid,
      )
      ..[WasteKmcGatt.wetWeightUuid] = _findCharacteristic(
        wetService,
        WasteKmcGatt.wetWeightUuid,
      )
      ..[WasteKmcGatt.wetSensorStatusUuid] = _findCharacteristic(
        wetService,
        WasteKmcGatt.wetSensorStatusUuid,
      )
      ..[WasteKmcGatt.wetTareUuid] = _findCharacteristic(
        wetService,
        WasteKmcGatt.wetTareUuid,
      )
      ..[WasteKmcGatt.wetCalibrateUuid] = _findCharacteristic(
        wetService,
        WasteKmcGatt.wetCalibrateUuid,
      )
      ..[WasteKmcGatt.gasCompositionUuid] = _findCharacteristic(
        inspectionService,
        WasteKmcGatt.gasCompositionUuid,
      )
      ..[WasteKmcGatt.mixAlertUuid] = _findCharacteristic(
        inspectionService,
        WasteKmcGatt.mixAlertUuid,
      )
      ..[WasteKmcGatt.sortDoneUuid] = _findCharacteristic(
        inspectionService,
        WasteKmcGatt.sortDoneUuid,
      )
      ..[WasteKmcGatt.deviceStatusUuid] = _findCharacteristic(
        systemService,
        WasteKmcGatt.deviceStatusUuid,
      );

    await _subscribe(WasteKmcGatt.drySensorStatusUuid);
    await _subscribe(WasteKmcGatt.wetSensorStatusUuid);
    await _subscribe(WasteKmcGatt.dryTareUuid);
    await _subscribe(WasteKmcGatt.wetTareUuid);
    await _subscribe(WasteKmcGatt.mixAlertUuid);
    await _subscribe(WasteKmcGatt.sortDoneUuid);
    await _subscribe(WasteKmcGatt.deviceStatusUuid);

    _persistedState = await _stateStore.load();
    _sortChangedSincePersisted = false;
    await _readCharacteristic(WasteKmcGatt.drySensorStatusUuid);
    await _readCharacteristic(WasteKmcGatt.wetSensorStatusUuid);
    await _readCharacteristic(WasteKmcGatt.sortDoneUuid, initial: true);
    await _readCharacteristic(WasteKmcGatt.mixAlertUuid, initial: true);
    await _readCharacteristic(WasteKmcGatt.deviceStatusUuid);
    await _readCharacteristic(WasteKmcGatt.dryTareUuid);
    await _readCharacteristic(WasteKmcGatt.wetTareUuid);
    await _readCharacteristic(WasteKmcGatt.dryCalibrateUuid);
    await _readCharacteristic(WasteKmcGatt.wetCalibrateUuid);
    await readWeightsAndGas();
  }

  Future<void> _subscribe(Guid uuid, {bool debug = false}) async {
    final characteristic = _characteristics[uuid];
    if (characteristic == null) {
      throw StateError('Missing characteristic $uuid');
    }
    final subscription = characteristic.lastValueStream.listen(
      (value) => unawaited(_handleCharacteristic(uuid, value)),
    );
    (debug ? _debugCharacteristicSubscriptions : _characteristicSubscriptions)
        .add(subscription);
    await characteristic.setNotifyValue(true);
  }

  Future<void> openCalibrationDebug() async {
    await _subscribe(
      WasteKmcGatt.dryCalibrateUuid,
      debug: true,
    ); // DEBUG-CALIBRATE
    await _subscribe(
      WasteKmcGatt.wetCalibrateUuid,
      debug: true,
    ); // DEBUG-CALIBRATE
    await _readCharacteristic(WasteKmcGatt.dryCalibrateUuid); // DEBUG-CALIBRATE
    await _readCharacteristic(WasteKmcGatt.wetCalibrateUuid); // DEBUG-CALIBRATE
  }

  Future<void> closeCalibrationDebug() async {
    for (final subscription in _debugCharacteristicSubscriptions) {
      // DEBUG-CALIBRATE
      await subscription.cancel(); // DEBUG-CALIBRATE
    }
    _debugCharacteristicSubscriptions.clear(); // DEBUG-CALIBRATE
    for (final uuid in [
      WasteKmcGatt.dryCalibrateUuid,
      WasteKmcGatt.wetCalibrateUuid,
    ]) {
      // DEBUG-CALIBRATE
      await _characteristics[uuid]?.setNotifyValue(false); // DEBUG-CALIBRATE
    }
  }

  Future<void> tareBoth({bool force = false}) async {
    await Future.wait([
      // TARE
      tareBin(dry: true, force: force), // TARE
      tareBin(dry: false, force: force), // TARE
    ]); // TARE
  }

  Future<void> tareBin({required bool dry, bool force = false}) async {
    final notifier = dry ? dryTareState : wetTareState; // TARE
    final uuid = dry
        ? WasteKmcGatt.dryTareUuid
        : WasteKmcGatt.wetTareUuid; // TARE
    notifier.value = CommandState.busy; // TARE
    await _writeCommandWithBondRetry(
      uuid,
      encodeTareCommand(force: force),
    ); // TARE
    final deadline = DateTime.now().add(const Duration(seconds: 15)); // TARE
    while (DateTime.now().isBefore(deadline)) {
      // TARE
      final state = notifier.value; // TARE
      if (state == CommandState.done) return; // TARE
      if (state == CommandState.unstable) {
        // TARE
        throw StateError(
          'Unstable: stop the engine or wait, then retry',
        ); // TARE
      }
      if (state == CommandState.sensorFault) {
        // TARE
        throw StateError('Sensor fault'); // TARE
      }
      if (state == CommandState.binNotEmpty && !force) {
        // TARE
        throw BinNotEmptyException(dry ? 'Dry' : 'Wet'); // TARE
      }
      await Future<void>.delayed(const Duration(milliseconds: 100)); // TARE
    }
    throw TimeoutException('${dry ? 'Dry' : 'Wet'} tare timed out'); // TARE
  }

  Future<void> quickCalibrate({
    required bool dry,
    required int massGrams,
  }) => // DEBUG-CALIBRATE
      _quickCalibrateAndRead(dry: dry, massGrams: massGrams); // DEBUG-CALIBRATE

  Future<void> _quickCalibrateAndRead({
    // DEBUG-CALIBRATE
    required bool dry, // DEBUG-CALIBRATE
    required int massGrams, // DEBUG-CALIBRATE
  }) async {
    // DEBUG-CALIBRATE
    await _writeCommandWithBondRetry(
      // DEBUG-CALIBRATE
      // DEBUG-CALIBRATE
      dry
          ? WasteKmcGatt.dryCalibrateUuid
          : WasteKmcGatt.wetCalibrateUuid, // DEBUG-CALIBRATE
      encodeCalibrateCommand(1, massGrams), // DEBUG-CALIBRATE
    ); // DEBUG-CALIBRATE
    await Future<void>.delayed(
      const Duration(milliseconds: 500),
    ); // DEBUG-CALIBRATE
    await _readCharacteristic(
      // DEBUG-CALIBRATE
      dry
          ? WasteKmcGatt.dryWeightUuid
          : WasteKmcGatt.wetWeightUuid, // DEBUG-CALIBRATE
    ); // DEBUG-CALIBRATE
  } // DEBUG-CALIBRATE

  Future<void> calibrateCommand({
    required bool dry,
    required int opcode,
    int? massGrams,
  }) => // DEBUG-CALIBRATE
  _writeCommandWithBondRetry(
    // DEBUG-CALIBRATE
    dry
        ? WasteKmcGatt.dryCalibrateUuid
        : WasteKmcGatt.wetCalibrateUuid, // DEBUG-CALIBRATE
    encodeCalibrateCommand(opcode, massGrams), // DEBUG-CALIBRATE
  ); // DEBUG-CALIBRATE

  Future<void> _writeCommandWithBondRetry(Guid uuid, List<int> value) async {
    await _ensureBonded();
    var retried = false;
    while (true) {
      try {
        await _characteristics[uuid]!.write(value, withoutResponse: false);
        return;
      } catch (error) {
        final text = error.toString().toLowerCase();
        if (text.contains('0x80')) {
          throw StateError('Device busy, wait for the result');
        }
        final needsBond = text.contains('0x05') || text.contains('0x0f');
        if (!needsBond || retried) rethrow;
        retried = true;
        await _ensureBonded(force: true);
      }
    }
  }

  Future<void> _ensureBonded({bool force = false}) async {
    final device = _device;
    if (device == null) throw StateError('BLE device is not connected');
    final dynamic nativeDevice = device;
    if (!force) {
      try {
        final state = await nativeDevice.bondState.first;
        if (state.toString().toLowerCase().contains('bonded')) return;
      } catch (_) {
        // Some platforms do not expose bondState; createBond is still required.
      }
    }
    await nativeDevice.createBond();
  }

  Future<void> _clearCharacteristicSubscriptions() async {
    for (final subscription in _characteristicSubscriptions) {
      await subscription.cancel();
    }
    _characteristicSubscriptions.clear();
  }

  Future<void> _readCharacteristic(Guid uuid, {bool initial = false}) async {
    final characteristic = _characteristics[uuid];
    if (characteristic == null) {
      throw StateError('Missing characteristic $uuid');
    }
    final value = await characteristic.read();
    await _handleCharacteristic(uuid, value, initial: initial);
  }

  Future<void> _handleCharacteristic(
    Guid uuid,
    List<int> value, {
    bool initial = false,
  }) async {
    if (uuid == WasteKmcGatt.dryWeightUuid) {
      _updateSnapshot(dryWeightGrams: decodeWeight(value));
    } else if (uuid == WasteKmcGatt.wetWeightUuid) {
      _updateSnapshot(wetWeightGrams: decodeWeight(value));
    } else if (uuid == WasteKmcGatt.drySensorStatusUuid) {
      _updateSnapshot(dryStatus: decodeSensorStatus(value));
    } else if (uuid == WasteKmcGatt.wetSensorStatusUuid) {
      _updateSnapshot(wetStatus: decodeSensorStatus(value));
    } else if (uuid == WasteKmcGatt.dryTareUuid) {
      dryTareState.value = decodeCommandState(value);
    } else if (uuid == WasteKmcGatt.wetTareUuid) {
      wetTareState.value = decodeCommandState(value);
    } else if (uuid == WasteKmcGatt.dryCalibrateUuid) {
      dryCalibrateStatus.value = decodeCalibrateStatus(value);
    } else if (uuid == WasteKmcGatt.wetCalibrateUuid) {
      wetCalibrateStatus.value = decodeCalibrateStatus(value);
    } else if (uuid == WasteKmcGatt.gasCompositionUuid) {
      _updateSnapshot(gasRaw: decodeGasComposition(value));
    } else if (uuid == WasteKmcGatt.mixAlertUuid) {
      await _handleMixAlert(decodeMixAlert(value), initial: initial);
    } else if (uuid == WasteKmcGatt.sortDoneUuid) {
      await _handleSortDone(decodeSortDone(value), initial: initial);
    } else if (uuid == WasteKmcGatt.deviceStatusUuid) {
      _updateSnapshot(deviceStatus: decodeDeviceStatus(value));
    } else {
      throw StateError('Unexpected characteristic $uuid');
    }
  }

  Future<void> _handleSortDone(int counter, {required bool initial}) async {
    if (initial) {
      _sortChangedSincePersisted = didSortDoneChange(
        _persistedState?.sortDoneCounter,
        counter,
      );
      if (_sortChangedSincePersisted) {
        isMixAlertActive.value = false;
      }
    } else if (_sortDoneCounter != null && _sortDoneCounter != counter) {
      isMixAlertActive.value = false;
    }
    _sortDoneCounter = counter;
    _updateSnapshot(sortDone: counter);
    await _savePersistedState();
  }

  Future<void> _handleMixAlert(bool mixed, {required bool initial}) async {
    isMixAlertActive.value = initial
        ? shouldShowInitialMixAlert(
            mixed: mixed,
            sortChangedSincePersisted: _sortChangedSincePersisted,
          )
        : mixed;
    _updateSnapshot(mixed: isMixAlertActive.value);
    await _savePersistedState();
  }

  Future<void> _savePersistedState() async {
    final counter = _sortDoneCounter;
    if (counter == null) return;
    _persistedState = BlePersistedState(
      mixAlertActive: isMixAlertActive.value,
      sortDoneCounter: counter,
    );
    await _stateStore.save(_persistedState!);
  }

  void _updateSnapshot({
    int? dryWeightGrams,
    int? wetWeightGrams,
    SensorStatus? dryStatus,
    SensorStatus? wetStatus,
    List<int>? gasRaw,
    bool? mixed,
    int? sortDone,
    DeviceStatus? deviceStatus,
  }) {
    final current = snapshot.value;
    if (current == null) return;
    snapshot.value = current.copyWith(
      dryWeightGrams: dryWeightGrams,
      wetWeightGrams: wetWeightGrams,
      dryStatus: dryStatus,
      wetStatus: wetStatus,
      gasRaw: gasRaw,
      mixed: mixed,
      sortDone: sortDone,
      deviceStatus: deviceStatus,
    );
  }

  void _scheduleReconnect() {
    if (_disposed || _device == null || _reconnectTimer?.isActive == true) {
      return;
    }
    _reconnectTimer = Timer(const Duration(seconds: 3), () async {
      try {
        await _connectAndConfigure();
      } catch (error) {
        debugPrint('WasteKMC reconnect failed: $error');
      }
    });
  }

  BluetoothService _findService(List<BluetoothService> services, Guid uuid) {
    for (final service in services) {
      if (service.uuid == uuid) return service;
    }
    throw StateError('Missing GATT service $uuid');
  }

  BluetoothCharacteristic _findCharacteristic(
    BluetoothService service,
    Guid uuid,
  ) {
    for (final characteristic in service.characteristics) {
      if (characteristic.uuid == uuid) return characteristic;
    }
    throw StateError('Missing GATT characteristic $uuid');
  }
}
