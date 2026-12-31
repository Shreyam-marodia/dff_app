import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../app_controller.dart';
import '../gps_service.dart';
import '../native_navigation_service.dart';
import '../route_service.dart';
import '../stop_list.dart';
import 'reading_screen.dart';

class RouteStopScreen extends StatefulWidget {
  const RouteStopScreen({required this.controller, super.key});

  final WasteKmcAppController controller;

  @override
  State<RouteStopScreen> createState() => _RouteStopScreenState();
}

class _RouteStopScreenState extends State<RouteStopScreen> {
  final MapController _mapController = MapController();
  final RouteService _routeService = RouteService();
  final NativeNavigationService _nativeNavigationService =
      NativeNavigationService();
  StopEntry? _selected;
  List<LatLng> _route = const [];
  RouteResult? _routeResult;
  bool _mapMode = true;
  bool _loadingRoute = false;
  String? _offlineRouteKey;
  Timer? _gpsTimer;

  @override
  void initState() {
    super.initState();
    widget.controller.stopListSync.latest.addListener(_stopsChanged);
    widget.controller.gpsPosition.addListener(_gpsChanged);
    widget.controller.refreshGps().catchError((_) {});
    _gpsTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      widget.controller.refreshGps().catchError((_) {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _stopsChanged());
  }

  void _stopsChanged() {
    final stops =
        widget.controller.stopListSync.latest.value?.stops ?? const [];
    if (!mounted) return;
    final pending = stops.where((stop) => stop.status == StopStatus.pending);
    if (_selected == null ||
        !stops.any((stop) => stop.stopId == _selected!.stopId)) {
      _selected = pending.isEmpty
          ? (stops.isEmpty ? null : stops.first)
          : pending.first;
    }
    if (_selected?.status == StopStatus.done) {
      _nativeNavigationService.clearOfflineRoute(reason: 'stop completed');
      _offlineRouteKey = null;
    }
    setState(() {});
    _loadRoute();
  }

  void _gpsChanged() {
    if (mounted) setState(() {});
    _loadRoute();
  }

  Future<void> _loadRoute() async {
    final stop = _selected;
    final gps = widget.controller.gpsPosition.value;
    if (stop == null || gps == null || _loadingRoute) return;
    setState(() => _loadingRoute = true);
    final routeResult = await _routeService.routeWithMetadata(
      from: LatLng(gps.lat, gps.lon),
      to: LatLng(stop.lat, stop.lon),
    );
    final routeKey = offlineRegionKey(stop.stopId, routeResult.points);
    final geometryHash = offlineRegionGeometryHash(routeResult.points);
    if (_offlineRouteKey != null && _offlineRouteKey != routeKey) {
      await _nativeNavigationService.clearOfflineRoute(reason: 'route changed');
    }
    if (!mounted) return;
    setState(() {
      _routeResult = routeResult;
      _route = routeResult.points;
      _loadingRoute = false;
    });
    _offlineRouteKey = routeKey;
    final bounds = offlineRegionBounds(routeResult.points).paddedByMeters(1000);
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds(
          LatLng(bounds.minLat, bounds.minLon),
          LatLng(bounds.maxLat, bounds.maxLon),
        ),
        padding: const EdgeInsets.all(32),
      ),
    );
    try {
      await _nativeNavigationService.prepareOfflineRoute(
        bounds: bounds,
        styleUrl: 'https://tiles.openfreemap.org/styles/liberty',
        regionKey: routeKey,
        stopId: stop.stopId,
        geometryHash: geometryHash,
      );
    } catch (_) {
      // Flutter map remains usable if native offline caching is unavailable.
    }
  }

  @override
  void dispose() {
    widget.controller.stopListSync.latest.removeListener(_stopsChanged);
    widget.controller.gpsPosition.removeListener(_gpsChanged);
    _gpsTimer?.cancel();
    _routeService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<StopListPayload?>(
      valueListenable: widget.controller.stopListSync.latest,
      builder: (context, payload, _) {
        if (payload == null) {
          return _empty(
            context,
            Icons.cloud_download_outlined,
            'No route loaded yet',
            'Your cached route will appear when it is available.',
          );
        }
        if (payload.stops.isEmpty) {
          return _empty(
            context,
            Icons.route_outlined,
            'No stops today',
            'There are no assigned stops for today.',
          );
        }
        final selected = _selected;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.map_outlined),
                    label: Text('Map'),
                  ),
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.list_alt),
                    label: Text('Stops'),
                  ),
                ],
                selected: {_mapMode},
                onSelectionChanged: (value) =>
                    setState(() => _mapMode = value.first),
              ),
            ),
            Expanded(
              child: _mapMode ? _buildMap(payload) : _buildList(payload),
            ),
            if (selected != null)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Row(
                    children: [
                      Expanded(child: _selectedCard(context, selected)),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: selected.status == StopStatus.pending
                            ? () => _openReading(payload, selected)
                            : null,
                        icon: const Icon(Icons.sensors),
                        label: const Text('Read'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildList(StopListPayload payload) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: payload.stops.length,
      itemBuilder: (context, index) {
        final stop = payload.stops[index];
        final selected = _selected?.stopId == stop.stopId;
        return Card(
          color: selected
              ? Theme.of(context).colorScheme.primaryContainer
              : null,
          child: ListTile(
            minVerticalPadding: 12,
            leading: Icon(
              _statusIcon(stop.status),
              color: _statusColor(stop.status),
            ),
            title: Text(
              stop.stopId,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${stop.status.name} • ${stop.radiusM.toStringAsFixed(0)} m radius',
            ),
            onTap: () => _select(stop),
            trailing: Wrap(
              spacing: 4,
              children: [
                if (stop.status == StopStatus.pending)
                  IconButton(
                    tooltip: 'Start Turn-by-Turn',
                    icon: const Icon(Icons.turn_right),
                    onPressed: () => _startTurnByTurn(stop),
                  ),
                IconButton(
                  tooltip: 'Open in Google Maps',
                  icon: const Icon(Icons.navigation_outlined),
                  onPressed: () => _navigate(stop),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMap(StopListPayload payload) {
    final gps = widget.controller.gpsPosition.value;
    final selected = _selected;
    final center = selected == null
        ? LatLng(payload.stops.first.lat, payload.stops.first.lon)
        : LatLng(selected.lat, selected.lon);
    final markers = payload.stops
        .map(
          (stop) => Marker(
            point: LatLng(stop.lat, stop.lon),
            width: 42,
            height: 42,
            child: GestureDetector(
              onTap: () => _select(stop),
              child: Icon(
                Icons.location_pin,
                color: _statusColor(stop.status),
                size: 38,
              ),
            ),
          ),
        )
        .toList();
    if (gps != null) {
      markers.add(
        Marker(
          point: LatLng(gps.lat, gps.lon),
          width: 28,
          height: 28,
          child: const Icon(Icons.my_location, color: Colors.blue, size: 26),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: FlutterMap(
        mapController: _mapController,
        options: MapOptions(initialCenter: center, initialZoom: 15),
        children: [
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.example.ddf_app',
          ),
          const RichAttributionWidget(
            attributions: [TextSourceAttribution('OpenStreetMap contributors')],
          ),
          if (_route.length > 1)
            PolylineLayer(
              polylines: [
                Polyline(points: _route, color: Colors.blue, strokeWidth: 5),
              ],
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
          MarkerLayer(markers: markers),
        ],
      ),
    );
  }

  Widget _selectedCard(BuildContext context, StopEntry stop) => Card(
    elevation: 4,
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stop.stopId,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            stop.status.name.toUpperCase(),
            style: TextStyle(color: _statusColor(stop.status), fontSize: 12),
          ),
          if (_routeResult != null)
            Text(
              '${(_routeResult!.distanceM / 1000).toStringAsFixed(1)} km'
              '${_routeResult!.durationSeconds == null ? '' : ' • ${(Duration(seconds: _routeResult!.durationSeconds!.round()).inMinutes)} min'}',
            ),
          if (_loadingRoute) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
            const Text('Preparing map and route…'),
          ],
          FilledButton.icon(
            onPressed: stop.status == StopStatus.pending &&
                    !_loadingRoute &&
                    _routeResult != null
                ? () => _startTurnByTurn(stop)
                : null,
            icon: const Icon(Icons.turn_right),
            label: const Text('Start Turn-by-Turn'),
          ),
          TextButton.icon(
            onPressed: () => _navigate(stop),
            icon: const Icon(Icons.navigation_outlined),
            label: const Text('Navigate'),
          ),
        ],
      ),
    ),
  );

  Widget _empty(
    BuildContext context,
    IconData icon,
    String title,
    String message,
  ) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 16),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );

  void _select(StopEntry stop) {
    setState(() => _selected = stop);
    _loadRoute();
  }

  Future<void> _openReading(StopListPayload payload, StopEntry stop) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReadingScreen(
          controller: widget.controller,
          date: payload.date,
          stop: stop,
        ),
      ),
    );
  }

  Future<void> _navigate(StopEntry stop) async {
    try {
      final result = await _nativeNavigationService.launchGoogleMaps(
        lat: stop.lat,
        lon: stop.lon,
      );
      if (!mounted || result.status == GoogleMapsLaunchStatus.launched) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Google Maps app was not found; opened web Maps.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to open Google Maps: $error')),
      );
    }
  }

  Future<void> _startTurnByTurn(StopEntry stop) async {
    try {
      final result = await _nativeNavigationService.start(
        stopId: stop.stopId,
        destLat: stop.lat,
        destLon: stop.lon,
        regionKey: _offlineRouteKey,
      );
      if (!mounted || result.isSuccess || result.isCancelled) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message ?? 'Navigation failed (${result.code})'),
        ),
      );
    } on GpsException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cannot start navigation: ${error.reason}')),
      );
    } on TimeoutException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Navigation timed out. The map preview is still available.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Navigation unavailable: $error')));
    }
  }

  IconData _statusIcon(StopStatus status) => switch (status) {
    StopStatus.pending => Icons.pending_actions,
    StopStatus.done => Icons.check_circle,
    StopStatus.missed => Icons.cancel,
  };

  Color _statusColor(StopStatus status) => switch (status) {
    StopStatus.pending => Colors.orange,
    StopStatus.done => Colors.green,
    StopStatus.missed => Colors.red,
  };
}
