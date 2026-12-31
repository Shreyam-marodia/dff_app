import 'package:geolocator/geolocator.dart';

class GpsPosition {
  const GpsPosition({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    this.speedMps = 0,
    required this.isMocked,
  });

  final double lat;
  final double lon;
  final double accuracyM;
  final double speedMps;
  final bool isMocked;
}

class GpsException implements Exception {
  const GpsException(this.reason);

  final String reason;

  @override
  String toString() => reason;
}

abstract interface class LocationProvider {
  Future<bool> isLocationServiceEnabled();

  Future<LocationPermission> checkPermission();

  Future<LocationPermission> requestPermission();

  Future<Position> getCurrentPosition();
}

class GeolocatorLocationProvider implements LocationProvider {
  @override
  Future<bool> isLocationServiceEnabled() =>
      Geolocator.isLocationServiceEnabled();

  @override
  Future<LocationPermission> checkPermission() => Geolocator.checkPermission();

  @override
  Future<LocationPermission> requestPermission() =>
      Geolocator.requestPermission();

  @override
  Future<Position> getCurrentPosition() {
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.best,
        timeLimit: Duration(seconds: 15),
      ),
    );
  }
}

class GpsService {
  GpsService({LocationProvider? provider, this.maxAccuracyM = 20})
    : _provider = provider ?? GeolocatorLocationProvider();

  final LocationProvider _provider;
  final double maxAccuracyM;

  Future<GpsPosition> getCurrentPosition() async {
    if (!await _provider.isLocationServiceEnabled()) {
      throw const GpsException('Location services are disabled');
    }

    var permission = await _provider.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await _provider.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const GpsException('Location permission is permanently denied');
    }
    if (permission == LocationPermission.denied) {
      throw const GpsException('Location permission was denied');
    }
    if (permission == LocationPermission.unableToDetermine) {
      throw const GpsException('Unable to determine location permission');
    }

    final position = await _provider.getCurrentPosition();
    if (position.isMocked) {
      throw const GpsException('Mock location detected');
    }
    if (position.accuracy > maxAccuracyM) {
      throw GpsException(
        'GPS accuracy ${position.accuracy.toStringAsFixed(1)} m '
        'is above the ${maxAccuracyM.toStringAsFixed(1)} m limit',
      );
    }
    return GpsPosition(
      lat: position.latitude,
      lon: position.longitude,
      accuracyM: position.accuracy,
      speedMps: position.speed,
      isMocked: position.isMocked,
    );
  }
}
