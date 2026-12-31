// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../app_controller.dart';
import '../ble_service.dart';
import '../ble_decoders.dart';
import '../debug/debug_flags.dart'; // DEBUG-CALIBRATE
import '../debug/calibration_debug_screen.dart'; // DEBUG-CALIBRATE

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

  Future<void> _startTare() async {
    if (!widget.controller.bleClient.isConnected.value) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start-of-day tare'),
        content: const Text('Keep the truck still before starting tare.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Start tare'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.controller.bleClient.tareBoth();
    } on BinNotEmptyException catch (error) {
      if (!mounted) return;
      final force = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Bin not empty'),
          content: Text('${error.bin} bin is not empty. Force tare anyway?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Force tare'),
            ),
          ],
        ),
      );
      if (force == true) {
        await widget.controller.bleClient.tareBoth(force: true);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Widget _tareStatus(
    String label,
    ValueNotifier<CommandState?> notifier,
    bool tared,
  ) {
    return ValueListenableBuilder<CommandState?>(
      valueListenable: notifier,
      builder: (context, state, _) {
        final text = tared
            ? 'Tared'
            : state == null
            ? 'Not tared'
            : commandStateLabel(state);
        final busy =
            state == CommandState.busy || state == CommandState.accepted;
        return ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: Text(text),
          trailing: busy
              ? const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(),
                )
              : null,
        );
      },
    );
  }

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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ESP32-S3 connected')));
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
            ValueListenableBuilder<WasteKmcBleSnapshot?>(
              valueListenable: widget.controller.bleClient.snapshot,
              builder: (context, snapshot, _) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Start-of-day tare',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      const Text('Keep the truck still before pressing tare.'),
                      _tareStatus(
                        'Dry bin',
                        widget.controller.bleClient.dryTareState,
                        snapshot?.dryStatus?.tared ?? false,
                      ),
                      _tareStatus(
                        'Wet bin',
                        widget.controller.bleClient.wetTareState,
                        snapshot?.wetStatus?.tared ?? false,
                      ),
                      FilledButton.icon(
                        onPressed: widget.controller.bleClient.isConnected.value
                            ? _startTare
                            : null,
                        icon: const Icon(Icons.balance),
                        label: const Text('Start tare'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (kEnableCalibrationDebugScreen) // DEBUG-CALIBRATE
              ValueListenableBuilder<bool>(
                // DEBUG-CALIBRATE
                valueListenable:
                    widget.controller.bleClient.isConnected, // DEBUG-CALIBRATE
                builder: (context, connected, _) => OutlinedButton.icon(
                  // DEBUG-CALIBRATE
                  onPressed: connected
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => CalibrationDebugScreen(
                              client: widget.controller.bleClient,
                            ),
                          ),
                        )
                      : null, // DEBUG-CALIBRATE
                  icon: const Icon(Icons.science), // DEBUG-CALIBRATE
                  label: const Text('Debug calibrate'), // DEBUG-CALIBRATE
                ), // DEBUG-CALIBRATE
              ), // DEBUG-CALIBRATE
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
