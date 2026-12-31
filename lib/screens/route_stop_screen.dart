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
        padding: const EdgeInsets.fromLTRB(32, 84, 32, 224),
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
    final colors = Theme.of(context).colorScheme;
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
        return Stack(
          children: [
            Positioned.fill(
              child: _mapMode
                  ? _buildMap(context, payload)
                  : _buildList(context, payload),
            ),
            Positioned(
              top: 12,
              left: 16,
              right: 16,
              child: Center(
                child: Material(
                  elevation: _mapMode ? 3 : 0,
                  color: colors.surface.withValues(alpha: _mapMode ? 0.96 : 1),
                  borderRadius: BorderRadius.circular(14),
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
              ),
            ),
            if (selected != null)
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: SafeArea(
                  top: false,
                  child: _selectedCard(context, payload, selected),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildList(BuildContext context, StopListPayload payload) {
    final colors = Theme.of(context).colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 72, 16, 224),
      itemCount: payload.stops.length,
      itemBuilder: (context, index) {
        final stop = payload.stops[index];
        final isSelected = _selected?.stopId == stop.stopId;
        final statusColor = _statusColor(context, stop.status);
        return Card(
          color: isSelected
              ? colors.primaryContainer.withValues(alpha: 0.6)
              : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: isSelected
                  ? colors.primary
                  : colors.outlineVariant.withValues(alpha: 0.6),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 6,
            ),
            leading: CircleAvatar(
              backgroundColor: statusColor.withValues(alpha: 0.16),
              foregroundColor: statusColor,
              child: stop.status == StopStatus.done
                  ? const Icon(Icons.check, size: 20)
                  : stop.status == StopStatus.missed
                  ? const Icon(Icons.close, size: 20)
                  : Text(
                      '${index + 1}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
            ),
            title: Text(
              'Stop ${index + 1}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${stop.status.name.toUpperCase()} • ${stop.radiusM.toStringAsFixed(0)} m radius • ${_shortStopId(stop.stopId)}',
            ),
            onTap: () => _select(stop),
            trailing: Wrap(
              spacing: 4,
              children: [
                if (stop.status == StopStatus.pending)
                  IconButton.filledTonal(
                    tooltip: 'Start Turn-by-Turn',
                    icon: const Icon(Icons.turn_right, size: 20),
                    onPressed: () => _startTurnByTurn(stop),
                  ),
                IconButton.outlined(
                  tooltip: 'Open in Google Maps',
                  icon: const Icon(Icons.navigation_outlined, size: 20),
                  onPressed: () => _navigate(stop),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMap(BuildContext context, StopListPayload payload) {
    final gps = widget.controller.gpsPosition.value;
    final selected = _selected;
    final center = selected == null
        ? LatLng(payload.stops.first.lat, payload.stops.first.lon)
        : LatLng(selected.lat, selected.lon);
    final markers = <Marker>[];
    for (var i = 0; i < payload.stops.length; i++) {
      final stop = payload.stops[i];
      final isSelected = selected?.stopId == stop.stopId;
      final color = _statusColor(context, stop.status);
      final size = isSelected ? 42.0 : 32.0;
      markers.add(
        Marker(
          point: LatLng(stop.lat, stop.lon),
          width: size + 8,
          height: size + 8,
          child: GestureDetector(
            onTap: () => _select(stop),
            child: Center(
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  border: Border.all(
                    color: Colors.white,
                    width: isSelected ? 3.5 : 2.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: isSelected ? 8 : 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: stop.status == StopStatus.done
                    ? Icon(Icons.check, color: Colors.white, size: size * 0.5)
                    : Text(
                        '${i + 1}',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: isSelected ? 15 : 12,
                        ),
                      ),
              ),
            ),
          ),
        ),
      );
    }
    if (gps != null) {
      markers.add(
        Marker(
          point: LatLng(gps.lat, gps.lon),
          width: 36,
          height: 36,
          child: Center(
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF1565C0).withValues(alpha: 0.22),
              ),
              alignment: Alignment.center,
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF1565C0),
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(initialCenter: center, initialZoom: 15),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.ddf_app',
        ),
        const RichAttributionWidget(
          alignment: AttributionAlignment.bottomLeft,
          attributions: [TextSourceAttribution('OpenStreetMap contributors')],
        ),
        if (_route.length > 1)
          PolylineLayer(
            polylines: [
              Polyline(
                points: _route,
                color: Colors.white.withValues(alpha: 0.92),
                strokeWidth: 9,
              ),
              Polyline(
                points: _route,
                color: const Color(0xFF1565C0),
                strokeWidth: 5,
              ),
            ],
          ),
        CircleLayer(
          circles: payload.stops
              .map(
                (stop) => CircleMarker(
                  point: LatLng(stop.lat, stop.lon),
                  radius: stop.radiusM,
                  useRadiusInMeter: true,
                  color: _statusColor(
                    context,
                    stop.status,
                  ).withValues(alpha: 0.14),
                  borderStrokeWidth: 2,
                  borderColor: _statusColor(context, stop.status),
                ),
              )
              .toList(),
        ),
        MarkerLayer(markers: markers),
      ],
    );
  }

  Widget _selectedCard(
    BuildContext context,
    StopListPayload payload,
    StopEntry stop,
  ) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final statusColor = _statusColor(context, stop.status);
    final index = payload.stops.indexWhere((s) => s.stopId == stop.stopId);
    final stopTitle = index >= 0
        ? 'Stop ${index + 1} of ${payload.stops.length}'
        : 'Stop';
    final routeSummary = _routeResult != null
        ? '${(_routeResult!.distanceM / 1000).toStringAsFixed(1)} km'
              '${_routeResult!.durationSeconds == null ? '' : ' • ${Duration(seconds: _routeResult!.durationSeconds!.round()).inMinutes} min'}'
        : (_loadingRoute ? 'Calculating route…' : 'Route pending GPS');
    final isPending = stop.status == StopStatus.pending;

    return Card(
      elevation: 6,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 3,
            child: _loadingRoute
                ? const LinearProgressIndicator()
                : const SizedBox.shrink(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              stopTitle,
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _shortStopId(stop.stopId),
                            style: textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        stop.status.name.toUpperCase(),
                        style: textTheme.labelSmall?.copyWith(
                          color: statusColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '$routeSummary • ${stop.radiusM.toStringAsFixed(0)} m zone',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: isPending
                            ? () => _openReading(payload, stop)
                            : null,
                        icon: const Icon(Icons.sensors, size: 18),
                        label: const Text('Read'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed:
                            isPending && !_loadingRoute && _routeResult != null
                            ? () => _startTurnByTurn(stop)
                            : null,
                        icon: const Icon(Icons.turn_right, size: 18),
                        label: const Text('Turn-by-Turn'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _navigate(stop),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Google Maps'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _shortStopId(String stopId) {
    final cleaned = stopId.startsWith('stop-') ? stopId.substring(5) : stopId;
    final short = cleaned.length > 6 ? cleaned.substring(0, 6) : cleaned;
    return '#${short.toUpperCase()}';
  }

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
        const SnackBar(
          content: Text('Google Maps app was not found; opened web Maps.'),
        ),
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

  Color _statusColor(BuildContext context, StopStatus status) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return switch (status) {
      StopStatus.pending =>
        isDark ? const Color(0xFFFFB74D) : const Color(0xFFD16D00),
      StopStatus.done =>
        isDark ? const Color(0xFF66BB6A) : const Color(0xFF1B7A4B),
      StopStatus.missed => Theme.of(context).colorScheme.error,
    };
  }
}
