import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:sqlite3/sqlite3.dart';

/// Fabrique une base au **schéma v1** : trajets seuls, avant les repères.
///
/// C'est l'état d'un appareil qui a installé une des toutes premières
/// versions. La migration doit le faire monter jusqu'au schéma courant sans
/// rien perdre et sans lever.
void _createV1Database(String path) {
  final db = sqlite3.open(path);
  db.execute('''
    CREATE TABLE trips (
      id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
      started_at INTEGER NOT NULL,
      ended_at INTEGER,
      distance_m REAL NOT NULL DEFAULT 0
    );
  ''');
  db.execute('''
    CREATE TABLE track_points (
      id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
      trip_id INTEGER NOT NULL REFERENCES trips (id) ON DELETE CASCADE,
      lat REAL NOT NULL,
      lon REAL NOT NULL,
      accuracy_m REAL NOT NULL,
      altitude_m REAL,
      speed_mps REAL,
      recorded_at INTEGER NOT NULL
    );
  ''');
  // Un trajet réel, pour prouver qu'il survit à la migration.
  db.execute(
    'INSERT INTO trips (started_at, ended_at, distance_m) VALUES (?, ?, ?)',
    [1704067200, 1704070800, 1234.5],
  );
  db.execute('PRAGMA user_version = 1');
  db.dispose(); // ignore: deprecated_member_use
}

void main() {
  test('un appareil au schéma v1 démarre sans « duplicate column »', () async {
    // Le défaut : onUpgrade appelait `createTable(markers)` pour un
    // from < 2 — ce qui crée déjà la table avec TOUTES ses colonnes
    // actuelles — puis `addColumn(confirms)` pour un from < 3, sur une
    // colonne qui existe donc déjà. SQLite levait « duplicate column name:
    // confirms », la migration échouait, et la base devenait inutilisable.
    final dir = await Directory.systemTemp.createTemp('gpstracker_mig_v1');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/app.sqlite';

    _createV1Database(path);

    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);

    // Force l'ouverture, donc la migration.
    final trips = await db.select(db.trips).get();
    expect(trips, hasLength(1), reason: 'le trajet v1 doit survivre');
    expect(trips.single.distanceM, closeTo(1234.5, 0.01));

    // La table markers doit exister ET accepter les colonnes de la v3.
    await db.into(db.markers).insert(
          MarkersCompanion.insert(
            lat: 48.85,
            lon: 2.29,
            kind: 'police',
            createdAt: DateTime.utc(2026),
            confirms: const Value(2),
            denies: const Value(0),
          ),
        );
    final markers = await db.select(db.markers).get();
    expect(markers, hasLength(1));
    expect(markers.single.confirms, 2);
  });

  test('un appareil au schéma v2 gagne les colonnes de confirmation', () async {
    // Ici la table markers existe SANS confirms/denies/last_seen_at : la
    // migration doit les AJOUTER, contrairement au cas v1 où elles sont déjà
    // là. C'est la distinction que le correctif doit faire.
    final dir = await Directory.systemTemp.createTemp('gpstracker_mig_v2');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/app.sqlite';

    final raw = sqlite3.open(path);
    raw.execute('''
      CREATE TABLE trips (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        started_at INTEGER NOT NULL, ended_at INTEGER,
        distance_m REAL NOT NULL DEFAULT 0);
    ''');
    raw.execute('''
      CREATE TABLE track_points (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        trip_id INTEGER NOT NULL REFERENCES trips (id) ON DELETE CASCADE,
        lat REAL NOT NULL, lon REAL NOT NULL, accuracy_m REAL NOT NULL,
        altitude_m REAL, speed_mps REAL, recorded_at INTEGER NOT NULL);
    ''');
    raw.execute('''
      CREATE TABLE markers (
        id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
        lat REAL NOT NULL, lon REAL NOT NULL, kind TEXT NOT NULL,
        note TEXT, created_at INTEGER NOT NULL);
    ''');
    raw.execute(
      'INSERT INTO markers (lat, lon, kind, created_at) VALUES (?, ?, ?, ?)',
      [48.85, 2.29, 'accident', 1704067200],
    );
    raw.execute('PRAGMA user_version = 2');
    raw.dispose(); // ignore: deprecated_member_use

    final db = AppDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);

    // Le repère v2 survit, et confirms vaut son défaut 0.
    final markers = await db.select(db.markers).get();
    expect(markers, hasLength(1));
    expect(markers.single.kind, 'accident');
    expect(markers.single.confirms, 0);

    // Et la colonne est bien inscriptible.
    await db.update(db.markers).write(const MarkersCompanion(confirms: Value(1)));
    final after = await db.select(db.markers).get();
    expect(after.single.confirms, 1);
  });
}
