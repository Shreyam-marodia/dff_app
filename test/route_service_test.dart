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
  test('region key includes stop id and SHA-256 geometry hash', () {
    const geometry = [LatLng(22.5726, 88.3639), LatLng(22.574, 88.365)];
    expect(offlineRegionKey('stop-1', geometry), offlineRegionKey('stop-1', geometry));
    expect(offlineRegionKey('stop-1', geometry), isNot(offlineRegionKey('stop-2', geometry)));
    expect(
      offlineRegionKey('stop-1', geometry),
      isNot(offlineRegionKey('stop-1', [...geometry, const LatLng(22.575, 88.366)])),
    );
  });

  test('offline region bounds round route geometry to five decimals', () {
    final bounds = offlineRegionBounds(const [
      LatLng(22.572601, 88.363901),
      LatLng(22.574009, 88.365009),
    ]);
    expect(bounds.minLat, 22.57260);
    expect(bounds.minLon, 88.36390);
    expect(bounds.maxLat, 22.57401);
    expect(bounds.maxLon, 88.36501);
  });

  test('lookahead uses fallback, normal speed, and clamps', () {
    expect(lookaheadMetersForSpeed(3 / 3.6), 300);
    expect(lookaheadMetersForSpeed(10 / 3.6), 300);
    expect(lookaheadMetersForSpeed(50 / 3.6), 625);
    expect(lookaheadMetersForSpeed(100 / 3.6), 1250);
    expect(lookaheadMetersForSpeed(200 / 3.6), 2000);
  });

  test('lookahead zoom uses 512px formula and clamps 14 to 18', () {
    const latitude = 22.5726;
    expect(lookaheadZoom(latitude: latitude, viewHeightDp: 800, lookaheadMeters: 300), closeTo(16.8, 0.2));
    expect(lookaheadZoom(latitude: latitude, viewHeightDp: 800, lookaheadMeters: 625), closeTo(15.8, 0.2));
    expect(lookaheadZoom(latitude: latitude, viewHeightDp: 800, lookaheadMeters: 1250), closeTo(14.8, 0.2));
    expect(lookaheadZoom(latitude: latitude, viewHeightDp: 800, lookaheadMeters: 2000), closeTo(14.1, 0.2));
    expect(lookaheadZoom(latitude: latitude, viewHeightDp: 800, lookaheadMeters: 1), 18);
  });

  test('visible route cuts at lookahead and keeps a short route intact', () {
    final route = [const LatLng(0, 0), const LatLng(0, 0.001), const LatLng(0, 0.002)];
    final cut = visibleRouteForLookahead(route, 100);
    expect(cut.length, 2);
    expect(cut.last.longitude, greaterThan(0));
    expect(visibleRouteForLookahead(route, 1000).length, 3);
  });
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
