import 'package:drift/drift.dart';

import '../core/geo_sample.dart';
import '../core/trip_stats.dart';
import 'database.dart';

/// Seul point d'accès à la base. Les écrans ne touchent jamais drift
/// directement.
class TripRepository {
  TripRepository(this._db);

  final AppDatabase _db;

  Future<int> startTrip(DateTime at) =>
      _db.into(_db.trips).insert(TripsCompanion.insert(startedAt: at));

  Future<void> addPoint(int tripId, GeoSample s) =>
      _db.into(_db.trackPoints).insert(
            TrackPointsCompanion.insert(
              tripId: tripId,
              lat: s.lat,
              lon: s.lon,
              accuracyM: s.accuracyM,
              recordedAt: s.recordedAt,
              altitudeM: Value(s.altitudeM),
              speedMps: Value(s.speedMps),
            ),
          );

  /// Clôt le trajet et fige sa distance. Un trajet sans point est supprimé
  /// plutôt que laissé vide dans l'historique.
  Future<void> finishTrip(int tripId, DateTime at) async {
    final samples = await pointsOf(tripId);
    if (samples.isEmpty) {
      await deleteTrip(tripId);
      return;
    }
    final stats = computeStats(samples);
    await (_db.update(_db.trips)..where((t) => t.id.equals(tripId))).write(
      TripsCompanion(
        endedAt: Value(at),
        distanceM: Value(stats.distanceM),
      ),
    );
  }

  /// Trajets terminés, du plus récent au plus ancien.
  Stream<List<Trip>> watchTrips() {
    final q = _db.select(_db.trips)
      ..where((t) => t.endedAt.isNotNull())
      ..orderBy([(t) => OrderingTerm.desc(t.startedAt)]);
    return q.watch();
  }

  /// Totaux de l'historique.
  ///
  /// Calculés par la base : additionner côté Dart obligerait à charger tous
  /// les trajets en mémoire pour afficher trois chiffres.
  Stream<({int count, double distanceM, Duration duration})> watchTotals() {
    final count = _db.trips.id.count();
    final distance = _db.trips.distanceM.sum();
    final query = _db.selectOnly(_db.trips)
      ..addColumns([count, distance])
      ..where(_db.trips.endedAt.isNotNull());

    return query.watchSingle().asyncMap((row) async {
      // La durée n'est pas une colonne : elle se déduit des bornes, et
      // SQLite les stocke en secondes epoch.
      final trips = await (_db.select(_db.trips)
            ..where((t) => t.endedAt.isNotNull()))
          .get();
      var total = Duration.zero;
      for (final t in trips) {
        total += t.endedAt!.difference(t.startedAt);
      }
      return (
        count: row.read(count) ?? 0,
        distanceM: row.read(distance) ?? 0,
        duration: total,
      );
    });
  }

  Future<Trip?> tripById(int id) =>
      (_db.select(_db.trips)..where((t) => t.id.equals(id)))
          .getSingleOrNull();

  /// Tri par horodatage, puis par id.
  ///
  /// drift stocke les `dateTime` en secondes entières : deux points de la
  /// même seconde seraient sinon ordonnés arbitrairement.
  List<OrderClauseGenerator<$TrackPointsTable>> get _chronological => [
        (p) => OrderingTerm.asc(p.recordedAt),
        (p) => OrderingTerm.asc(p.id),
      ];

  Future<List<GeoSample>> pointsOf(int tripId) async {
    final q = _db.select(_db.trackPoints)
      ..where((p) => p.tripId.equals(tripId))
      ..orderBy(_chronological);
    return (await q.get()).map(_toSample).toList();
  }

  Stream<List<GeoSample>> watchPointsOf(int tripId) {
    final q = _db.select(_db.trackPoints)
      ..where((p) => p.tripId.equals(tripId))
      ..orderBy(_chronological);
    return q.watch().map((rows) => rows.map(_toSample).toList());
  }

  /// Clôt les trajets qu'un crash a laissés ouverts.
  ///
  /// `watchTrips()` filtre `endedAt IS NOT NULL` : un trajet jamais clos
  /// devenait invisible dans l'historique tout en occupant la base, sans
  /// aucun moyen de le supprimer. On le ferme à l'heure de son DERNIER
  /// POINT — surtout pas à `now`, sinon une nuit de veille se transforme en
  /// durée de trajet.
  Future<int> recoverDanglingTrips() async {
    final open =
        await (_db.select(_db.trips)..where((t) => t.endedAt.isNull())).get();
    for (final trip in open) {
      final last = await _lastPointAt(trip.id);
      // finishTrip supprime de lui-même un trajet resté sans point.
      await finishTrip(trip.id, last ?? trip.startedAt);
    }
    return open.length;
  }

  Future<DateTime?> _lastPointAt(int tripId) async {
    final q = _db.select(_db.trackPoints)
      ..where((p) => p.tripId.equals(tripId))
      ..orderBy([
        (p) => OrderingTerm.desc(p.recordedAt),
        (p) => OrderingTerm.desc(p.id),
      ])
      ..limit(1);
    return (await q.getSingleOrNull())?.recordedAt;
  }

  /// Réinsère un trajet supprimé, avec ses points.
  ///
  /// Un nouvel identifiant est attribué : l'ancien peut avoir été réutilisé.
  /// Ce qui compte est que le trajet réapparaisse à sa date, pas qu'il
  /// retrouve son numéro.
  Future<int> restoreTrip({
    required DateTime startedAt,
    DateTime? endedAt,
    required double distanceM,
    required List<GeoSample> points,
  }) async {
    final id = await _db.into(_db.trips).insert(
          TripsCompanion.insert(
            startedAt: startedAt,
            endedAt: Value(endedAt),
            distanceM: Value(distanceM),
          ),
        );
    for (final p in points) {
      await addPoint(id, p);
    }
    return id;
  }

  Future<void> deleteTrip(int id) =>
      (_db.delete(_db.trips)..where((t) => t.id.equals(id))).go();

  /// Efface toute trace de localisation. Exposé dans l'écran Réglages.
  Future<void> deleteEverything() async {
    await _db.delete(_db.trackPoints).go();
    await _db.delete(_db.trips).go();
  }

  static GeoSample _toSample(TrackPointRow r) => GeoSample(
        lat: r.lat,
        lon: r.lon,
        accuracyM: r.accuracyM,
        recordedAt: r.recordedAt,
        altitudeM: r.altitudeM,
        speedMps: r.speedMps,
      );
}
