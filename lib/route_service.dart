import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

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
          return coordinates
              .map((point) {
                final pair = point as List<dynamic>;
                return LatLng(
                  (pair[1] as num).toDouble(),
                  (pair[0] as num).toDouble(),
                );
              })
              .toList(growable: false);
        }
      }
    } catch (_) {
      // Offline/dead-zone fallback below.
    }
    return [from, to];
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
}
