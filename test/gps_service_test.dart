import 'package:ddf_app/gps_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class FakeLocationProvider implements LocationProvider {
  FakeLocationProvider({
    this.enabled = true,
    this.permission = LocationPermission.whileInUse,
    this.position,
  });

  bool enabled;
  LocationPermission permission;
  Position? position;
  int requestCount = 0;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<Position> getCurrentPosition() async {
    if (position == null) throw StateError('No position configured');
    return position!;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;

  @override
  Future<LocationPermission> requestPermission() async {
    requestCount++;
    return permission;
  }
}

Position position({double accuracy = 5, bool isMocked = false}) {
  return Position(
    longitude: 56.78,
    latitude: 12.34,
    timestamp: DateTime(2026),
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
    isMocked: isMocked,
  );
}

void main() {
  test('valid GPS position is accepted', () async {
    final provider = FakeLocationProvider(position: position());
    final result = await GpsService(provider: provider).getCurrentPosition();
    expect(result.lat, 12.34);
    expect(result.lon, 56.78);
    expect(result.accuracyM, 5);
  });

  test('mock location is rejected', () async {
    final provider = FakeLocationProvider(position: position(isMocked: true));
    expect(
      GpsService(provider: provider).getCurrentPosition(),
      throwsA(
        isA<GpsException>().having(
          (error) => error.reason,
          'reason',
          'Mock location detected',
        ),
      ),
    );
  });

  test('accuracy above the configured limit is rejected', () async {
    final provider = FakeLocationProvider(position: position(accuracy: 25));
    expect(
      GpsService(provider: provider, maxAccuracyM: 20).getCurrentPosition(),
      throwsA(isA<GpsException>()),
    );
  });

  test('permission denial returns an explicit reason', () async {
    final provider = FakeLocationProvider(
      permission: LocationPermission.denied,
      position: position(),
    );
    expect(
      GpsService(provider: provider).getCurrentPosition(),
      throwsA(
        isA<GpsException>().having(
          (error) => error.reason,
          'reason',
          'Location permission was denied',
        ),
      ),
    );
  });
}
