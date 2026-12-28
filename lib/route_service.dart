import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class RouteService {
  RouteService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<List<LatLng>> routeOrStraightLine({
    required LatLng from,
    required LatLng to,
  }) async {
    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
        '?overview=full&geometries=geojson',
      );
      final response = await _client.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final routes = body['routes'] as List<dynamic>?;
        final geometry = routes?.firstOrNull as Map<String, dynamic>?;
        final coordinates = geometry?['geometry'] is Map<String, dynamic>
            ? (geometry!['geometry'] as Map<String, dynamic>)['coordinates']
                  as List<dynamic>?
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
}
