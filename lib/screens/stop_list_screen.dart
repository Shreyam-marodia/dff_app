// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../app_controller.dart';
import '../stop_list.dart';
import 'reading_screen.dart';

class StopListScreen extends StatefulWidget {
  const StopListScreen({required this.controller, this.embedded = false, super.key});

  final WasteKmcAppController controller;
  final bool embedded;

  @override
  State<StopListScreen> createState() => _StopListScreenState();
}

class _StopListScreenState extends State<StopListScreen> {
  final MapController _mapController = MapController();
  StopEntry? _selected;

  @override
  void initState() {
    super.initState();
    widget.controller.stopListSync.latest.addListener(_onStopListChanged);
  }

  void _onStopListChanged() {
    final payload = widget.controller.stopListSync.latest.value;
    if (!mounted || payload == null) return;
    final pending = payload.stops
        .where((stop) => stop.status == StopStatus.pending)
        .toList(growable: false);
    setState(() {
      _selected ??= pending.isEmpty ? null : pending.first;
    });
  }

  @override
  void dispose() {
    widget.controller.stopListSync.latest.removeListener(_onStopListChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Today’s stops'),
        actions: [
          IconButton(
            tooltip: 'Refresh stops',
            onPressed: () async {
              try {
                await widget.controller.stopListSync.refresh();
              } catch (error) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(error.toString())));
              }
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ValueListenableBuilder<StopListPayload?>(
        valueListenable: widget.controller.stopListSync.latest,
        builder: (context, payload, _) {
          if (payload == null) {
            return const Center(
              child: Text('Waiting for retained stop list...'),
            );
          }
          if (payload.stops.isEmpty) {
            return const Center(child: Text('No stops are assigned today'));
          }
          final selected = _selected;
          return Column(
            children: [
              Expanded(flex: 2, child: _buildMap(payload)),
              Expanded(
                flex: 3,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: payload.stops
                      .map(
                        (stop) => Card(
                          color: selected?.stopId == stop.stopId
                              ? Theme.of(context).colorScheme.primaryContainer
                              : null,
                          child: ListTile(
                            leading: Icon(_statusIcon(stop.status)),
                            title: Text(stop.stopId),
                            subtitle: Text(
                              '${stop.status.name} • '
                              '${stop.radiusM.toStringAsFixed(0)} m radius',
                            ),
                            onTap: stop.status == StopStatus.pending
                                ? () => setState(() => _selected = stop)
                                : null,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: selected == null
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ReadingScreen(
                              controller: widget.controller,
                              date: payload.date,
                              stop: selected,
                            ),
                          ),
                        ),
                  child: const Text('Open selected stop'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMap(StopListPayload payload) {
    final center = _selected == null
        ? LatLng(payload.stops.first.lat, payload.stops.first.lon)
        : LatLng(_selected!.lat, _selected!.lon);
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(initialCenter: center, initialZoom: 15),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.ddf_app',
        ),
        CircleLayer(
          circles: payload.stops
              .map(
                (stop) => CircleMarker(
                  point: LatLng(stop.lat, stop.lon),
                  radius: stop.radiusM,
                  useRadiusInMeter: true,
                  color: _statusColor(stop.status).withValues(alpha: 0.15),
                  borderStrokeWidth: 2,
                  borderColor: _statusColor(stop.status),
                ),
              )
              .toList(),
        ),
        MarkerLayer(
          markers: payload.stops
              .map(
                (stop) => Marker(
                  point: LatLng(stop.lat, stop.lon),
                  width: 36,
                  height: 36,
                  child: Icon(
                    Icons.location_pin,
                    color: _statusColor(stop.status),
                  ),
                ),
              )
              .toList(),
        ),
      ],
    );
  }

  IconData _statusIcon(StopStatus status) {
    return switch (status) {
      StopStatus.pending => Icons.pending_actions,
      StopStatus.done => Icons.check_circle,
      StopStatus.missed => Icons.cancel,
    };
  }

  Color _statusColor(StopStatus status) {
    return switch (status) {
      StopStatus.pending => Colors.orange,
      StopStatus.done => Colors.green,
      StopStatus.missed => Colors.red,
    };
  }
}
