// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../app_controller.dart';
import '../ble_service.dart';

class BleConnectionScreen extends StatefulWidget {
  const BleConnectionScreen({required this.controller, super.key});

  final WasteKmcAppController controller;

  @override
  State<BleConnectionScreen> createState() => _BleConnectionScreenState();
}

class _BleConnectionScreenState extends State<BleConnectionScreen> {
  StreamSubscription<List<ScanResult>>? _scanSubscription;
  List<ScanResult> _results = [];
  bool _isScanning = false;
  bool _isConnecting = false;
  String? _error;

  Future<void> _startScan() async {
    setState(() {
      _results = [];
      _isScanning = true;
      _error = null;
    });
    await _scanSubscription?.cancel();
    _scanSubscription = scanForDevices().listen((results) {
      if (mounted) setState(() => _results = results);
    });
    await Future<void>.delayed(const Duration(seconds: 6));
    if (mounted) setState(() => _isScanning = false);
  }

  Future<void> _connect(BluetoothDevice device) async {
    setState(() {
      _isConnecting = true;
      _error = null;
    });
    try {
      await stopScan();
      await widget.controller.bleClient.connect(device);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ESP32-S3 connected')),
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _isConnecting = false);
    }
  }

  @override
  void dispose() {
    _scanSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('BLE connection')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            ValueListenableBuilder<bool>(
              valueListenable: widget.controller.bleClient.isConnected,
              builder: (context, connected, _) => Chip(
                avatar: Icon(
                  connected
                      ? Icons.bluetooth_connected
                      : Icons.bluetooth_disabled,
                ),
                label: Text(connected ? 'BLE connected' : 'BLE disconnected'),
              ),
            ),
            const SizedBox(height: 12),
            ValueListenableBuilder<bool>(
              valueListenable: widget.controller.bleClient.isConnected,
              builder: (context, connected, _) => connected
                  ? OutlinedButton.icon(
                      onPressed: widget.controller.bleClient.disconnect,
                      icon: const Icon(Icons.bluetooth_disabled),
                      label: const Text('Disconnect ESP32-S3'),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _isScanning ? null : _startScan,
              icon: const Icon(Icons.bluetooth_searching),
              label: Text(_isScanning ? 'Scanning...' : 'Scan for truck'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            ..._results.map(
              (result) => Card(
                child: ListTile(
                  title: Text(WasteKmcBleClient.displayName(result)),
                  subtitle: Text('RSSI ${result.rssi}'),
                  trailing: _isConnecting
                      ? const CircularProgressIndicator()
                      : TextButton(
                          onPressed: () => _connect(result.device),
                          child: const Text('Connect'),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
