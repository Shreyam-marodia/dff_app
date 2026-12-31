import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'package:ddf_app/route_service.dart';

class _Client extends http.BaseClient {
  _Client(this.body);

  final String body;
  Map<String, dynamic>? request;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    this.request =
        jsonDecode(await request.finalize().bytesToString())
            as Map<String, dynamic>;
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(body)),
      200,
      headers: const {'content-type': 'application/json'},
    );
  }
}

void main() {
  test('route bounds add approximately one kilometre padding', () {
    const bounds = RouteBounds(
      minLat: 22.0,
      minLon: 88.0,
      maxLat: 22.01,
      maxLon: 88.01,
    );
    final padded = bounds.paddedByMeters(1000);
    expect(padded.minLat, lessThan(bounds.minLat));
    expect(padded.maxLat, greaterThan(bounds.maxLat));
    expect(padded.minLon, lessThan(bounds.minLon));
    expect(padded.maxLon, greaterThan(bounds.maxLon));
  });
  test('posts Valhalla options and decodes the saved OSRM geometry', () async {
    final fixture = await File(
      'test/fixtures/route_sample.json',
    ).readAsString();
    final client = _Client(fixture);
    final service = RouteService(
      client: client,
      routingBaseUrl: 'https://routing.example',
    );
    final points = await service.routeOrStraightLine(
      from: const LatLng(22.5726, 88.3639),
      to: const LatLng(22.574, 88.365),
    );
    expect(client.request?['costing'], 'truck');
    expect(client.request?['format'], 'osrm');
    expect(client.request?['banner_instructions'], true);
    expect(client.request?['voice_instructions'], true);
    expect(points.length, greaterThan(2));
    expect(points.first.latitude, closeTo(22.57285, 0.00001));
    expect(points.first.longitude, closeTo(88.364023, 0.00001));
    service.dispose();
  });
}
