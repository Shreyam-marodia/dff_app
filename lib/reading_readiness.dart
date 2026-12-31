import 'dart:math';

import 'gps_service.dart';
import 'stop_list.dart';

class ReadingReadiness {
  const ReadingReadiness({
    required this.isReady,
    required this.reason,
    this.distanceM,
    this.accuracyM,
  });

  final bool isReady;
  final String reason;
  final double? distanceM;
  final double? accuracyM;
}

const maxAcceptedGpsAccuracyM = 50.0;

ReadingReadiness evaluateReadingReadiness({
  required bool bleConnected,
  required GpsPosition? gps,
  required StopEntry? stop,
}) {
  if (!bleConnected) {
    return const ReadingReadiness(
      isReady: false,
      reason: 'BLE truck link is disconnected',
    );
  }
  if (gps == null) {
    return const ReadingReadiness(
      isReady: false,
      reason: 'GPS position is unavailable',
    );
  }
  if (gps.isMocked) {
    return const ReadingReadiness(
      isReady: false,
      reason: 'Mock location is not allowed',
    );
  }
  if (gps.accuracyM > maxAcceptedGpsAccuracyM) {
    return ReadingReadiness(
      isReady: false,
      reason: 'GPS too weak, wait for a better fix.',
      accuracyM: gps.accuracyM,
    );
  }
  if (stop == null) {
    return const ReadingReadiness(
      isReady: false,
      reason: 'Select a stop first',
    );
  }
  if (stop.status != StopStatus.pending) {
    return ReadingReadiness(
      isReady: false,
      reason: 'Stop is ${stop.status.name}',
    );
  }
  final distance = haversineDistanceM(gps.lat, gps.lon, stop.lat, stop.lon);
  if (distance - gps.accuracyM > stop.radiusM) {
    return ReadingReadiness(
      isReady: false,
      reason:
          '${distance.toStringAsFixed(1)} m from stop; '
          '${stop.radiusM.toStringAsFixed(1)} m radius',
      distanceM: distance,
      accuracyM: gps.accuracyM,
    );
  }
  return ReadingReadiness(
    isReady: true,
    reason: 'Ready to take reading',
    distanceM: distance,
    accuracyM: gps.accuracyM,
  );
}

double haversineDistanceM(double latA, double lonA, double latB, double lonB) {
  const earthRadiusM = 6371000.0;
  final latARadians = latA * pi / 180.0;
  final latBRadians = latB * pi / 180.0;
  final deltaLat = (latB - latA) * pi / 180.0;
  final deltaLon = (lonB - lonA) * pi / 180.0;
  final haversine =
      pow(sin(deltaLat / 2), 2) +
      cos(latARadians) * cos(latBRadians) * pow(sin(deltaLon / 2), 2);
  return 2 * earthRadiusM * asin(sqrt(haversine));
}
