import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:geolocator/geolocator.dart';

import 'database_helper.dart';

/// Starts a BLE scan and returns the live results as a stream, so the UI
/// can render devices as they're discovered.
///
/// NOTE: nothing in the original files actually called this — subscribeToScale
/// assumed a BluetoothDevice would just appear from nowhere. This (plus
/// connectToDevice below) is the missing piece that makes a real device
/// selectable from the UI.
Stream<List<ScanResult>> scanForDevices({Duration timeout = const Duration(seconds: 6)}) {
  FlutterBluePlus.startScan(timeout: timeout);
  return FlutterBluePlus.scanResults;
}

Future<void> stopScan() async {
  await FlutterBluePlus.stopScan();
}

/// Connects to a device. Throws if the connection fails — caller should
/// wrap this in a try/catch and show the error to the user.
Future<void> connectToDevice(BluetoothDevice device) async {
  await device.connect(timeout: const Duration(seconds: 10));
}

/// BUG FIX: the original code called Geolocator.getCurrentPosition() with no
/// permission check at all, which throws on a fresh install. This ensures
/// permission is requested first and fails gracefully otherwise.
Future<bool> _ensureLocationPermission() async {
  LocationPermission permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.deniedForever) {
    debugPrint('Location permission permanently denied — enable it in system settings.');
    return false;
  }
  return permission == LocationPermission.always || permission == LocationPermission.whileInUse;
}

Future<void> subscribeToScale(BluetoothDevice device, Guid serviceUuid, Guid charUuid) async {
  final hasLocationPermission = await _ensureLocationPermission();
  if (!hasLocationPermission) {
    debugPrint('Proceeding without GPS — logs will be saved with lat/lng 0,0.');
  }

  List<BluetoothService> services = await device.discoverServices();

  BluetoothCharacteristic? targetChar;
  for (var service in services) {
    if (service.uuid == serviceUuid) {
      for (var characteristic in service.characteristics) {
        if (characteristic.uuid == charUuid) {
          targetChar = characteristic;
        }
      }
    }
  }

  // BUG FIX: original code silently did nothing if the UUIDs didn't match
  // any service/characteristic on the device — no feedback at all.
  if (targetChar == null) {
    debugPrint('Could not find characteristic $charUuid on service $serviceUuid for this device.');
    return;
  }

  await targetChar.setNotifyValue(true);

  targetChar.lastValueStream.listen((value) async {
    if (value.isEmpty) return; // guard against empty/keepalive notifications

    // 1. Decode BLE bytes to weight (assuming ESP32 sends a string like "45.2")
    String weightStr = String.fromCharCodes(value);
    // BUG FIX: original silently defaulted unparsable payloads to 0.0kg and
    // logged them as if they were real readings. Now we just drop them.
    double? weight = double.tryParse(weightStr.trim());
    if (weight == null) {
      debugPrint('Ignoring unparsable weight payload: "$weightStr"');
      return;
    }

    // 2. Fetch GPS coordinates (falls back to 0,0 if permission/GPS unavailable)
    double lat = 0.0;
    double lng = 0.0;
    try {
      Position pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      lat = pos.latitude;
      lng = pos.longitude;
    } catch (e) {
      debugPrint('GPS fetch failed, logging with 0,0: $e');
    }

    // 3. Bundle and save offline
    await DatabaseHelper.instance.insertLog({
      'weight': weight,
      'lat': lat,
      'lng': lng,
      'timestamp': DateTime.now().toIso8601String(),
      'is_synced': 0, // Mark for sync
    });

    debugPrint('Saved offline: $weight kg at $lat, $lng');
  });
}
