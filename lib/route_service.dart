import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:crypto/crypto.dart';

String offlineRegionGeometryHash(List<LatLng> geometry) {
  final geometryString = geometry
      .map((point) => '${point.latitude.toStringAsFixed(5)},${point.longitude.toStringAsFixed(5)}')
      .join(';');
  final digest = sha256.convert(geometryString.codeUnits);
  return digest.toString();
}

String offlineRegionKey(String stopId, List<LatLng> geometry) {
  return '$stopId:${offlineRegionGeometryHash(geometry)}';
}

RouteBounds offlineRegionBounds(List<LatLng> geometry) {
  final rounded = geometry
      .map((point) => LatLng(
            double.parse(point.latitude.toStringAsFixed(5)),
            double.parse(point.longitude.toStringAsFixed(5)),
          ))
      .toList();
  final lats = rounded.map((point) => point.latitude);
  final lons = rounded.map((point) => point.longitude);
  return RouteBounds(
    minLat: lats.reduce(min),
    minLon: lons.reduce(min),
    maxLat: lats.reduce(max),
    maxLon: lons.reduce(max),
  );
}

double lookaheadMetersForSpeed(double speedMps) {
  final speed = speedMps < 0.8333333333 ? 10 / 3.6 : speedMps;
  return (speed * 45).clamp(300, 2000).toDouble();
}

double lookaheadZoom({
  required double latitude,
  required double viewHeightDp,
  required double lookaheadMeters,
}) {
  final raw = log(78271.52 * cos(latitude * pi / 180) * 0.6 * viewHeightDp /
          lookaheadMeters) /
      ln2;
  return raw.clamp(14, 18).toDouble();
}

List<LatLng> visibleRouteForLookahead(
  List<LatLng> route,
  double lookaheadMeters,
) {
  if (route.length < 2) return route;
  const distance = Distance();
  final visible = <LatLng>[route.first];
  var total = 0.0;
  for (var index = 1; index < route.length; index++) {
    final segment = distance.as(LengthUnit.Meter, route[index - 1], route[index]);
    if (total + segment >= lookaheadMeters) {
      final fraction = (lookaheadMeters - total) / segment;
      final previous = route[index - 1];
      final current = route[index];
      visible.add(LatLng(
        previous.latitude + (current.latitude - previous.latitude) * fraction,
        previous.longitude + (current.longitude - previous.longitude) * fraction,
      ));
      return visible;
    }
    visible.add(route[index]);
    total += segment;
  }
  return visible;
}

class RouteBounds {
  const RouteBounds({
    required this.minLat,
    required this.minLon,
    required this.maxLat,
    required this.maxLon,
  });

  final double minLat;
  final double minLon;
  final double maxLat;
  final double maxLon;

  RouteBounds paddedByMeters(double meters) {
    final latPad = meters / 111320.0;
    final midLat = (minLat + maxLat) / 2;
    final lonPad = meters / (111320.0 * (cos(midLat * pi / 180).abs().clamp(0.2, 1.0)));
    return RouteBounds(
      minLat: minLat - latPad,
      minLon: minLon - lonPad,
      maxLat: maxLat + latPad,
      maxLon: maxLon + lonPad,
    );
  }
}

class RouteResult {
  const RouteResult({
    required this.points,
    required this.distanceM,
    this.durationSeconds,
  });

  final List<LatLng> points;
  final double distanceM;
  final double? durationSeconds;

  RouteBounds get bounds {
    final lats = points.map((point) => point.latitude);
    final lons = points.map((point) => point.longitude);
    return RouteBounds(
      minLat: lats.reduce(min),
      minLon: lons.reduce(min),
      maxLat: lats.reduce(max),
      maxLon: lons.reduce(max),
    );
  }
}

class RouteService {
  RouteService({http.Client? client, String? routingBaseUrl})
    : _client = client ?? http.Client(),
      _routingBaseUrl =
          (routingBaseUrl ??
                  const String.fromEnvironment(
                    'WASTE_KMC_ROUTING_BASE_URL',
                    defaultValue: 'https://valhalla1.openstreetmap.de',
                  ))
              .replaceFirst(RegExp(r'/$'), '');

  final http.Client _client;
  final String _routingBaseUrl;

  Future<List<LatLng>> routeOrStraightLine({
    required LatLng from,
    required LatLng to,
  }) async {
    return (await routeWithMetadata(from: from, to: to)).points;
  }

  Future<RouteResult> routeWithMetadata({
    required LatLng from,
    required LatLng to,
  }) async {
    try {
      final uri = Uri.parse('$_routingBaseUrl/route');
      final response = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'locations': [
                {'lat': from.latitude, 'lon': from.longitude},
                {'lat': to.latitude, 'lon': to.longitude},
              ],
              'costing': 'truck',
              'format': 'osrm',
              'banner_instructions': true,
              'voice_instructions': true,
              'directions_options': {
                'units': 'kilometers',
                'language': 'en-GB',
              },
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final routes = body['routes'] as List<dynamic>?;
        final geometry = routes?.firstOrNull as Map<String, dynamic>?;
        final coordinates = geometry?['geometry'] is Map<String, dynamic>
            ? (geometry!['geometry'] as Map<String, dynamic>)['coordinates']
                  as List<dynamic>?
            : geometry?['geometry'] is List<dynamic>
            ? geometry!['geometry'] as List<dynamic>
            : geometry?['geometry'] is String
            ? _decodePolyline(geometry!['geometry'] as String)
            : null;
        if (coordinates != null && coordinates.length > 1) {
          final points = coordinates
              .map((point) {
                final pair = point as List<dynamic>;
                return LatLng(
                  (pair[1] as num).toDouble(),
                  (pair[0] as num).toDouble(),
                );
              })
              .toList(growable: false);
          final route = routes!.first as Map<String, dynamic>;
          return RouteResult(
            points: points,
            distanceM: (route['distance'] as num?)?.toDouble() ?? _polylineDistance(points),
            durationSeconds: (route['duration'] as num?)?.toDouble(),
          );
        }
      }
    } catch (_) {
      // Offline/dead-zone fallback below.
    }
    final points = [from, to];
    return RouteResult(points: points, distanceM: _polylineDistance(points));
  }

  void dispose() => _client.close();

  List<List<double>> _decodePolyline(String encoded) {
    var index = 0;
    var latitude = 0;
    var longitude = 0;
    final points = <List<double>>[];
    while (index < encoded.length) {
      var result = 0;
      var shift = 0;
      int byte;
      do {
        if (index >= encoded.length) return const [];
        byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      latitude += (result & 1) != 0 ? ~(result >> 1) : result >> 1;

      result = 0;
      shift = 0;
      do {
        if (index >= encoded.length) return const [];
        byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      longitude += (result & 1) != 0 ? ~(result >> 1) : result >> 1;
      points.add(<double>[longitude / 1e6, latitude / 1e6]);
    }
    return points;
  }

  double _polylineDistance(List<LatLng> points) {
    const distance = Distance();
    var total = 0.0;
    for (var index = 1; index < points.length; index++) {
      total += distance.as(LengthUnit.Meter, points[index - 1], points[index]);
    }
    return total;
  }
}
