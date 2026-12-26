import 'dart:convert';

class ReadingPayload {
  const ReadingPayload({
    required this.deviceId,
    required this.ts,
    required this.lat,
    required this.lon,
    required this.dryWeightKg,
    required this.dryStatus,
    required this.wetWeightKg,
    required this.wetStatus,
    required this.gasRaw,
    required this.mixed,
    required this.stopId,
    required this.gpsAccuracyM,
  });

  final String deviceId;
  final int ts;
  final double lat;
  final double lon;
  final double dryWeightKg;
  final int dryStatus;
  final double wetWeightKg;
  final int wetStatus;
  final List<int> gasRaw;
  final bool mixed;
  final String stopId;
  final double gpsAccuracyM;

  Map<String, dynamic> toJson() {
    return {
      'device_id': deviceId,
      'ts': ts,
      'lat': lat,
      'lon': lon,
      'bins': {
        'dry': {'weight_kg': dryWeightKg, 'status': dryStatus},
        'wet': {'weight_kg': wetWeightKg, 'status': wetStatus},
      },
      'inspection': {'gas_raw': gasRaw, 'mixed': mixed},
      'stop_id': stopId,
      'gps_accuracy_m': gpsAccuracyM,
    };
  }

  factory ReadingPayload.fromJson(Map<String, dynamic> json) {
    final bins = json['bins'] as Map<String, dynamic>;
    final dry = bins['dry'] as Map<String, dynamic>;
    final wet = bins['wet'] as Map<String, dynamic>;
    final inspection = json['inspection'] as Map<String, dynamic>;
    return ReadingPayload(
      deviceId: json['device_id'] as String,
      ts: json['ts'] as int,
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      dryWeightKg: (dry['weight_kg'] as num).toDouble(),
      dryStatus: dry['status'] as int,
      wetWeightKg: (wet['weight_kg'] as num).toDouble(),
      wetStatus: wet['status'] as int,
      gasRaw: (inspection['gas_raw'] as List).cast<int>(),
      mixed: inspection['mixed'] as bool,
      stopId: json['stop_id'] as String,
      gpsAccuracyM: (json['gps_accuracy_m'] as num).toDouble(),
    );
  }

  String toPayloadJson() => jsonEncode(toJson());

  factory ReadingPayload.fromPayloadJson(String payload) {
    return ReadingPayload.fromJson(jsonDecode(payload) as Map<String, dynamic>);
  }
}
