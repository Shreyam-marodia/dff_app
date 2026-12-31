// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import '../app_controller.dart';
import '../stop_list.dart';
import 'ble_connection_screen.dart';

class ReadingScreen extends StatefulWidget {
  const ReadingScreen({
    required this.controller,
    required this.date,
    required this.stop,
    super.key,
  });

  final WasteKmcAppController controller;
  final String date;
  final StopEntry stop;

  @override
  State<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends State<ReadingScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  void _refresh() {
    unawaited(
      widget.controller.refreshGps().catchError((Object error) {
        debugPrint('GPS refresh failed: $error');
      }),
    );
    unawaited(
      widget.controller.refreshBle().catchError((Object error) {
        debugPrint('BLE refresh failed: $error');
      }),
    );
  }

  Future<void> _takeReading() async {
    try {
      await widget.controller.takeReading(widget.date, widget.stop);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Reading queued successfully')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.stop.stopId)),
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
            ValueListenableBuilder(
              valueListenable: widget.controller.bleClient.snapshot,
              builder: (context, snapshot, _) {
                if (snapshot == null) {
                  return const Text('Waiting for BLE values...');
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!widget.controller.bleClient.isConnected.value)
                      Card(
                        color: Theme.of(context).colorScheme.errorContainer,
                        child: ListTile(
                          leading: const Icon(Icons.bluetooth_disabled),
                          title: const Text('Connect the ESP32-S3 to capture'),
                          subtitle: const Text(
                            'Stops and maps remain available offline.',
                          ),
                          trailing: TextButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => BleConnectionScreen(
                                  controller: widget.controller,
                                ),
                              ),
                            ),
                            child: const Text('Connect'),
                          ),
                        ),
                      ),
                    Text(
                      'Dry ${(snapshot.dryWeightGrams ?? 0) / 1000.0}'
                      ' kg',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    Text(
                      'Wet ${(snapshot.wetWeightGrams ?? 0) / 1000.0}'
                      ' kg',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    Text('Dry status: ${snapshot.dryStatus?.raw ?? "-"}'),
                    Text('Wet status: ${snapshot.wetStatus?.raw ?? "-"}'),
                    Text('Gas: ${snapshot.gasRaw?.join(", ") ?? "-"}'),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder(
              valueListenable: widget.controller.bleClient.isMixAlertActive,
              builder: (context, mixed, _) => Card(
                color: mixed
                    ? Theme.of(context).colorScheme.errorContainer
                    : null,
                child: ListTile(
                  leading: Icon(mixed ? Icons.warning : Icons.check_circle),
                  title: Text(mixed ? 'Mixed waste alert' : 'No mix alert'),
                ),
              ),
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder(
              valueListenable: widget.controller.gpsPosition,
              builder: (context, gps, _) => Text(
                gps == null
                    ? 'GPS unavailable'
                    : '${gps.lat.toStringAsFixed(6)}, '
                          '${gps.lon.toStringAsFixed(6)} '
                          '(${gps.accuracyM.toStringAsFixed(1)} m)',
              ),
            ),
            ValueListenableBuilder(
              valueListenable: widget.controller.gpsError,
              builder: (context, error, _) =>
                  error == null ? const SizedBox.shrink() : Text(error),
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder<int>(
              valueListenable: widget.controller.httpQueueSync.pendingCount,
              builder: (context, pending, _) =>
                  Text('$pending readings waiting to upload'),
            ),
            ValueListenableBuilder<int>(
              valueListenable: widget.controller.httpQueueSync.rejectedCount,
              builder: (context, rejected, _) =>
                  Text('$rejected readings rejected'),
            ),
            ValueListenableBuilder<String?>(
              valueListenable: widget.controller.httpQueueSync.lastError,
              builder: (context, error, _) =>
                  error == null ? const SizedBox.shrink() : Text(error),
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder<bool>(
              valueListenable: widget.controller.bleClient.isConnected,
              builder: (context, _, __) => ValueListenableBuilder(
                valueListenable: widget.controller.gpsPosition,
                builder: (context, _, __) {
                  final readiness = widget.controller.readiness(widget.stop);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        readiness.reason,
                        style: TextStyle(
                          color: readiness.isReady
                              ? Theme.of(context).colorScheme.primary
                              : Theme.of(context).colorScheme.error,
                        ),
                      ),
                      if (readiness.distanceM != null &&
                          readiness.accuracyM != null)
                        Text(
                          'Distance ${readiness.distanceM!.toStringAsFixed(1)} m '
                          '• accuracy ${readiness.accuracyM!.toStringAsFixed(1)} m',
                        ),
                      const SizedBox(height: 12),
                      ValueListenableBuilder<bool>(
                        valueListenable: widget.controller.isTakingReading,
                        builder: (context, taking, _) => FilledButton.icon(
                          onPressed: readiness.isReady && !taking
                              ? _takeReading
                              : null,
                          icon: const Icon(Icons.camera_alt),
                          label: Text(taking ? 'Saving...' : 'Take reading'),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
