import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'database_helper.dart';

enum StopStatus { pending, done, missed }

class StopEntry {
  const StopEntry({
    required this.stopId,
    required this.lat,
    required this.lon,
    required this.radiusM,
    required this.status,
  });

  final String stopId;
  final double lat;
  final double lon;
  final double radiusM;
  final StopStatus status;

  Map<String, dynamic> toJson() {
    return {
      'stop_id': stopId,
      'lat': lat,
      'lon': lon,
      'radius_m': radiusM,
      'status': status.name,
    };
  }

  factory StopEntry.fromJson(Map<String, dynamic> json) {
    final stopId = json['stop_id'];
    final lat = json['lat'];
    final lon = json['lon'];
    final radius = json['radius_m'];
    final status = json['status'];
    if (stopId is! String || stopId.isEmpty) {
      throw FormatException('stop_id must be a non-empty string');
    }
    if (lat is! num ||
        lon is! num ||
        radius is! num ||
        !lat.isFinite ||
        !lon.isFinite ||
        !radius.isFinite) {
      throw FormatException('Stop coordinates and radius must be finite');
    }
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180) {
      throw FormatException('Stop coordinates are out of range');
    }
    if (radius <= 0) {
      throw FormatException('radius_m must be positive');
    }
    if (status is! String) {
      throw FormatException('status must be a string');
    }
    final parsedStatus = StopStatus.values.where(
      (value) => value.name == status,
    );
    if (parsedStatus.isEmpty) {
      throw FormatException('Unknown stop status: $status');
    }
    return StopEntry(
      stopId: stopId,
      lat: lat.toDouble(),
      lon: lon.toDouble(),
      radiusM: radius.toDouble(),
      status: parsedStatus.single,
    );
  }
}

class StopListPayload {
  const StopListPayload({required this.date, required this.stops});

  final String date;
  final List<StopEntry> stops;

  Map<String, dynamic> toJson() {
    return {'date': date, 'stops': stops.map((stop) => stop.toJson()).toList()};
  }

  String toPayloadJson() => jsonEncode(toJson());

  factory StopListPayload.fromJson(Map<String, dynamic> json) {
    final date = json['date'];
    final stops = json['stops'];
    if (date is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
      throw FormatException('date must use YYYY-MM-DD');
    }
    if (stops is! List) {
      throw FormatException('stops must be a list');
    }
    final parsedStops = stops
        .map((value) {
          if (value is! Map) {
            throw FormatException('Each stop must be an object');
          }
          return StopEntry.fromJson(Map<String, dynamic>.from(value));
        })
        .toList(growable: false);
    return StopListPayload(date: date, stops: parsedStops);
  }

  factory StopListPayload.fromPayloadJson(String value) {
    return StopListPayload.fromJson(jsonDecode(value) as Map<String, dynamic>);
  }
}

abstract interface class StopListStore {
  Future<void> save(String deviceId, StopListPayload payload);

  Future<StopListPayload?> load(String deviceId, String date);

  Future<void> markDone(String deviceId, String date, String stopId);
}

class DatabaseStopListStore implements StopListStore {
  @override
  Future<void> save(String deviceId, StopListPayload payload) async {
    final database = await DatabaseHelper.instance.database;
    await database.transaction((transaction) async {
      await transaction.delete(
        'stop_lists',
        where: 'device_id = ? AND date = ?',
        whereArgs: [deviceId, payload.date],
      );
      for (final stop in payload.stops) {
        await transaction.insert('stop_lists', {
          'device_id': deviceId,
          'date': payload.date,
          'stop_id': stop.stopId,
          'lat': stop.lat,
          'lon': stop.lon,
          'radius_m': stop.radiusM,
          'status': stop.status.name,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  @override
  Future<StopListPayload?> load(String deviceId, String date) async {
    final database = await DatabaseHelper.instance.database;
    final rows = await database.query(
      'stop_lists',
      where: 'device_id = ? AND date = ?',
      whereArgs: [deviceId, date],
      orderBy: 'stop_id ASC',
    );
    if (rows.isEmpty) return null;
    return StopListPayload(
      date: date,
      stops: rows
          .map(
            (row) => StopEntry(
              stopId: row['stop_id'] as String,
              lat: row['lat'] as double,
              lon: row['lon'] as double,
              radiusM: row['radius_m'] as double,
              status: StopStatus.values.singleWhere(
                (value) => value.name == row['status'],
              ),
            ),
          )
          .toList(growable: false),
    );
  }

  @override
  Future<void> markDone(String deviceId, String date, String stopId) async {
    final database = await DatabaseHelper.instance.database;
    await database.update(
      'stop_lists',
      {'status': StopStatus.done.name},
      where: 'device_id = ? AND date = ? AND stop_id = ?',
      whereArgs: [deviceId, date, stopId],
    );
  }
}
