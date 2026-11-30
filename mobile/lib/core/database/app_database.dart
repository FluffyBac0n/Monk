import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../features/elevation/domain/route_point.dart';
import '../../features/stages/domain/stage.dart';
import 'stage_database_codec.dart';

typedef TrailCacheSummary = ({
  bool isOffline,
  double? elevationUpM,
  double? elevationDownM,
});

class AppDatabase {
  static const schemaVersion = 6;

  Database? _database;

  Future<Database> get database async {
    return _database ??= await openDatabase(
      p.join(await getDatabasesPath(), 'eurotrex.db'),
      version: schemaVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE stages (
            id TEXT NOT NULL,
            trail_id TEXT NOT NULL,
            sequence INTEGER NOT NULL,
            name TEXT NOT NULL,
            distance_from_path_km REAL,
            accumulated_distance_km REAL,
            segment_length_km REAL,
            elevation_up_m REAL,
            elevation_down_m REAL,
            altitude_m REAL,
            services_json TEXT NOT NULL,
            PRIMARY KEY (trail_id, id)
          )
        ''');
        await db.execute(
          'CREATE INDEX stages_trail_sequence '
          'ON stages (trail_id, sequence DESC)',
        );
        await _createRoutePointsTable(db);
        await _createSettingsTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _createRoutePointsTable(db);
        if (oldVersion < 3) await _createSettingsTable(db);
        if (oldVersion < 4) await _addStageElevationColumns(db);
        if (oldVersion < 5) await _addStageDistanceFromPathColumn(db);
        if (oldVersion < 6) {
          await db.execute('ALTER TABLE stages RENAME TO stages_legacy');
          await db.execute(
            'CREATE TABLE stages AS SELECT * FROM stages_legacy WHERE 0',
          );
          await db.execute(
            'CREATE UNIQUE INDEX stages_trail_id ON stages (trail_id, id)',
          );
          await db.execute('INSERT INTO stages SELECT * FROM stages_legacy');
          await db.execute('DROP TABLE stages_legacy');
          await db.execute(
            'CREATE INDEX stages_trail_sequence ON stages (trail_id, sequence DESC)',
          );
        }
      },
    );
  }

  Future<List<RoutePoint>> readRoutePoints(String trailId) async {
    final db = await database;
    final rows = await db.query(
      'route_points',
      where: 'trail_id = ?',
      whereArgs: [trailId],
      orderBy: 'point_index ASC',
    );
    return rows.map(_routePointFromRow).toList(growable: false);
  }

  static RoutePoint _routePointFromRow(Map<String, Object?> row) => RoutePoint(
    pointIndex: row['point_index']! as int,
    lat: (row['lat']! as num).toDouble(),
    lng: (row['lng']! as num).toDouble(),
    altitudeM: (row['altitude_m']! as num).toDouble(),
    distanceKm: (row['distance_km']! as num).toDouble(),
    reverseDistanceKm: (row['reverse_distance_km']! as num).toDouble(),
  );

  /// Read identity, geometry and stages from one consistent database snapshot.
  Future<
    ({
      Map<String, String> settings,
      List<RoutePoint> points,
      List<TrailStage> stages,
    })
  >
  readTrailSnapshot(String trailId) async {
    final db = await database;
    return db.transaction((txn) async {
      final settingsRows = await txn.query(
        'app_settings',
        where: 'key IN (?, ?)',
        whereArgs: ['trailRelease:$trailId', 'trailReleaseMeta:$trailId'],
      );
      final points = await txn.query(
        'route_points',
        where: 'trail_id = ?',
        whereArgs: [trailId],
        orderBy: 'point_index ASC',
      );
      final stages = await txn.query(
        'stages',
        where: 'trail_id = ?',
        whereArgs: [trailId],
        orderBy: 'sequence DESC',
      );
      return (
        settings: {
          for (final row in settingsRows)
            row['key']! as String: row['value']! as String,
        },
        points: points.map(_routePointFromRow).toList(growable: false),
        stages: stagesInRouteOrder(stages.map(_fromRow)),
      );
    });
  }

  Future<void> replaceRoutePoints(
    String trailId,
    List<RoutePoint> points,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete(
        'route_points',
        where: 'trail_id = ?',
        whereArgs: [trailId],
      );
      const batchSize = 500;
      for (var start = 0; start < points.length; start += batchSize) {
        final batch = txn.batch();
        final end = (start + batchSize).clamp(0, points.length);
        for (final point in points.sublist(start, end)) {
          batch.insert('route_points', {
            'trail_id': trailId,
            'point_index': point.pointIndex,
            'lat': point.lat,
            'lng': point.lng,
            'altitude_m': point.altitudeM,
            'distance_km': point.distanceKm,
            'reverse_distance_km': point.reverseDistanceKm,
          });
        }
        await batch.commit(noResult: true);
      }
    });
  }

  static Future<void> _createRoutePointsTable(Database db) async {
    await db.execute('''
      CREATE TABLE route_points (
        trail_id TEXT NOT NULL,
        point_index INTEGER NOT NULL,
        lat REAL NOT NULL,
        lng REAL NOT NULL,
        altitude_m REAL NOT NULL,
        distance_km REAL NOT NULL,
        reverse_distance_km REAL NOT NULL,
        PRIMARY KEY (trail_id, point_index)
      )
    ''');
    await db.execute(
      'CREATE INDEX route_points_trail_distance '
      'ON route_points (trail_id, distance_km)',
    );
  }

  static Future<void> _createSettingsTable(Database db) async {
    await db.execute('''
      CREATE TABLE app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _addStageElevationColumns(Database db) async {
    await db.execute('ALTER TABLE stages ADD COLUMN elevation_up_m REAL');
    await db.execute('ALTER TABLE stages ADD COLUMN elevation_down_m REAL');
  }

  static Future<void> _addStageDistanceFromPathColumn(Database db) async {
    await db.execute(
      'ALTER TABLE stages ADD COLUMN distance_from_path_km REAL',
    );
  }

  Future<Map<String, String>> readSettings() async {
    final db = await database;
    final rows = await db.query('app_settings');
    return {
      for (final row in rows) row['key']! as String: row['value']! as String,
    };
  }

  Future<void> writeSetting(String key, String value) async {
    final db = await database;
    await db.insert('app_settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Card metadata without decoding thousands of cached route coordinates.
  Future<TrailCacheSummary> readTrailCacheSummary(String trailId) async {
    final db = await database;
    return db.transaction((txn) async {
      final stages = (await txn.rawQuery(
        'SELECT COUNT(*) AS count, SUM(elevation_up_m) AS up, '
        'SUM(elevation_down_m) AS down FROM stages WHERE trail_id = ?',
        [trailId],
      )).single;
      final route = await txn.query(
        'route_points',
        columns: ['point_index'],
        where: 'trail_id = ?',
        whereArgs: [trailId],
        limit: 1,
      );
      return (
        isOffline: (stages['count'] as num) > 0 && route.isNotEmpty,
        elevationUpM: (stages['up'] as num?)?.toDouble(),
        elevationDownM: (stages['down'] as num?)?.toDouble(),
      );
    });
  }

  Future<List<TrailStage>> readStages(String trailId) async {
    final db = await database;
    final rows = await db.query(
      'stages',
      where: 'trail_id = ?',
      whereArgs: [trailId],
      orderBy: 'sequence DESC',
    );
    return stagesInRouteOrder(rows.map(_fromRow));
  }

  Future<void> replaceStages(String trailId, List<TrailStage> stages) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('stages', where: 'trail_id = ?', whereArgs: [trailId]);
      final batch = txn.batch();
      for (final stage in stages) {
        batch.insert('stages', encodeTrailStageRow(trailId, stage));
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> replaceTrailRelease(
    String trailId,
    String releaseId,
    List<RoutePoint> points,
    List<TrailStage> stages, {
    Map<String, Object?> metadata = const {},
    bool Function()? shouldWrite,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      // Recheck after acquiring the transaction: deletion may have queued first.
      if (shouldWrite != null && !shouldWrite()) return;
      await txn.delete(
        'route_points',
        where: 'trail_id = ?',
        whereArgs: [trailId],
      );
      await txn.delete('stages', where: 'trail_id = ?', whereArgs: [trailId]);
      // Bound platform-channel payloads while retaining one atomic transaction.
      for (var start = 0; start < points.length; start += 500) {
        final batch = txn.batch();
        final end = (start + 500).clamp(0, points.length);
        for (var index = start; index < end; index++) {
          final p = points[index];
          batch.insert('route_points', {
            'trail_id': trailId,
            'point_index': p.pointIndex,
            'lat': p.lat,
            'lng': p.lng,
            'altitude_m': p.altitudeM,
            'distance_km': p.distanceKm,
            'reverse_distance_km': p.reverseDistanceKm,
          });
        }
        await batch.commit(noResult: true);
      }
      final batch = txn.batch();
      for (final s in stages) {
        batch.insert('stages', encodeTrailStageRow(trailId, s));
      }
      batch.insert('app_settings', {
        'key': 'trailRelease:$trailId',
        'value': releaseId,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      batch.insert('app_settings', {
        'key': 'trailReleaseMeta:$trailId',
        'value': jsonEncode(metadata),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await batch.commit(noResult: true);
    });
  }

  Future<void> deleteTrailData(String trailId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('stages', where: 'trail_id = ?', whereArgs: [trailId]);
      await txn.delete(
        'route_points',
        where: 'trail_id = ?',
        whereArgs: [trailId],
      );
      await txn.delete(
        'app_settings',
        where: 'key = ?',
        whereArgs: ['trailRelease:$trailId'],
      );
      await txn.delete(
        'app_settings',
        where: 'key = ?',
        whereArgs: ['trailReleaseMeta:$trailId'],
      );
    });
  }

  TrailStage _fromRow(Map<String, Object?> row) => decodeTrailStageRow(row);
}
