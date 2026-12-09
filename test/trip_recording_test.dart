import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/location_state.dart';
import 'package:gps_tracker/core/marker_kind.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/data/marker_repository.dart';
import 'package:gps_tracker/features/map/map_controller.dart';
import 'package:gps_tracker/location/location_service.dart';
import 'package:gps_tracker/location/permission_flow.dart';
import 'package:gps_tracker/providers.dart';

/// Explose si on l'appelle : sert à prouver que le mode démo ne passe
/// jamais par la permission système (geolocator n'existe pas sur Windows).
class _ForbiddenPermissionFlow implements PermissionFlow {
  @override
  Future<LocationStatus> request() async =>
      throw StateError('le mode démo ne doit pas demander de permission');

  @override
  Future<void> openSystemSettings() async => throw StateError('interdit');

  @override
  Future<void> openLocationSettings() async => throw StateError('interdit');
}

/// Permission toujours accordée : on teste le chemin de données, pas l'OS.
class _GrantedPermissionFlow implements PermissionFlow {
  @override
  Future<LocationStatus> request() async => LocationStatus.ready;

  @override
  Future<void> openSystemSettings() async {}

  @override
  Future<void> openLocationSettings() async {}
}

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        permissionFlowProvider.overrideWithValue(_GrantedPermissionFlow()),
        locationServiceProvider.overrideWithValue(
          FakeLocationService(tick: const Duration(milliseconds: 10)),
        ),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  TrackingController ctrl() => container.read(trackingProvider.notifier);
  TrackingState state() => container.read(trackingProvider);

  test('enregistrement complet : démarrage, points, clôture, historique',
      () async {
    container.listen(trackingProvider, (_, __) {});

    await ctrl().enableLocation();
    expect(state().status, LocationStatus.ready);

    // Le flux alimente la position sans rien enregistrer.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(state().last, isNotNull, reason: 'une position doit arriver');
    expect(state().track, isEmpty, reason: 'rien ne s enregistre hors trajet');
    expect(await db.select(db.trackPoints).get(), isEmpty);

    await ctrl().startTrip();
    expect(state().isRecording, isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 200));
    final pointsPendant = state().track.length;
    expect(pointsPendant, greaterThan(3));

    await ctrl().stopTrip();
    expect(state().isRecording, isFalse);
    expect(state().track, isEmpty);

    // La base contient le trajet clôturé et ses points.
    final repo = container.read(tripRepositoryProvider);
    final trips = await repo.watchTrips().first;
    expect(trips.length, 1);

    final trip = trips.single;
    expect(trip.endedAt, isNotNull);
    expect(trip.distanceM, greaterThan(0),
        reason: 'la distance est figée à la clôture');

    final points = await repo.pointsOf(trip.id);
    expect(points.length, pointsPendant);
    expect(points.first.recordedAt.isAfter(points.last.recordedAt), isFalse);
  });

  test('le mode démo se passe entièrement de la permission système',
      () async {
    final demo = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        permissionFlowProvider.overrideWithValue(_ForbiddenPermissionFlow()),
        demoModeProvider.overrideWith((ref) => true),
        // Tick par défaut = 1 s : trop lent pour un test.
        locationServiceProvider.overrideWithValue(
          FakeLocationService(tick: const Duration(milliseconds: 10)),
        ),
      ],
    );
    addTearDown(demo.dispose);
    demo.listen(trackingProvider, (_, __) {});

    // Ne doit pas lever : la permission n'est jamais sollicitée.
    await demo.read(trackingProvider.notifier).enableLocation();
    expect(demo.read(trackingProvider).status, LocationStatus.ready);

    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(demo.read(trackingProvider).last, isNotNull,
        reason: 'la trace factice doit alimenter la position');
  });

  test('activer le mode démo bascule bien la source sur le faux GPS', () {
    final c = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(c.dispose);

    expect(c.read(locationServiceProvider), isA<GeolocatorLocationService>());
    c.read(demoModeProvider.notifier).state = true;
    // Le simulateur d'itinéraire, pas l'ancienne trace figée : la démo doit
    // suivre la route calculée pour que voix, sortie de route et arrivée se
    // déclenchent comme en vrai.
    expect(
      c.read(locationServiceProvider),
      isA<RouteSimulatorLocationService>(),
    );
    expect(
      c.read(locationServiceProvider),
      same(c.read(routeSimulatorProvider)),
      reason: 'le contrôleur de navigation doit pouvoir donner la route à '
          'cette instance précise',
    );
  });

  test('un trajet sans aucun point ne pollue pas l historique', () async {
    await ctrl().startTrip();
    await ctrl().stopTrip();
    expect(await container.read(tripRepositoryProvider).watchTrips().first,
        isEmpty);
  });

  test('supprimer un trajet efface ses points en cascade', () async {
    container.listen(trackingProvider, (_, __) {});
    await ctrl().enableLocation();
    await ctrl().startTrip();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await ctrl().stopTrip();

    final repo = container.read(tripRepositoryProvider);
    final trip = (await repo.watchTrips().first).single;
    expect(await db.select(db.trackPoints).get(), isNotEmpty);

    await repo.deleteTrip(trip.id);
    expect(await db.select(db.trackPoints).get(), isEmpty,
        reason: 'ON DELETE CASCADE doit nettoyer les points');
  });

  group('récupération après crash', () {
    test('un trajet laissé ouvert est clos à l heure de son dernier point',
        () async {
      // Simule une mort du processus : on écrit un trajet et ses points
      // sans jamais appeler finishTrip.
      final repo = container.read(tripRepositoryProvider);
      final start = DateTime.utc(2026, 5, 1, 10);
      final id = await repo.startTrip(start);
      for (var i = 0; i < 3; i++) {
        await repo.addPoint(
          id,
          GeoSample(
            lat: 48.85 + i * 0.001,
            lon: 2.29,
            accuracyM: 6,
            recordedAt: start.add(Duration(minutes: i)),
          ),
        );
      }

      // Avant réparation : invisible dans l historique.
      expect(await repo.watchTrips().first, isEmpty);

      expect(await repo.recoverDanglingTrips(), 1);

      final trips = await repo.watchTrips().first;
      expect(trips.length, 1);
      // La fin est l heure du dernier point, pas maintenant : sinon une
      // nuit de veille deviendrait une durée de trajet.
      //
      // Comparaison sur l INSTANT : drift stocke un epoch absolu et le relit
      // en heure locale, donc l égalité stricte de DateTime échouerait hors
      // du fuseau UTC alors que le moment est le bon.
      expect(
        trips.single.endedAt!.isAtSameMomentAs(
          start.add(const Duration(minutes: 2)),
        ),
        isTrue,
        reason: 'fin attendue ${start.add(const Duration(minutes: 2))}, '
            'obtenue ${trips.single.endedAt}',
      );
      expect(trips.single.distanceM, greaterThan(0));
    });

    test('un trajet ouvert sans aucun point est supprimé', () async {
      final repo = container.read(tripRepositoryProvider);
      await repo.startTrip(DateTime.utc(2026, 5, 1, 10));

      expect(await repo.recoverDanglingTrips(), 1);
      expect(await repo.watchTrips().first, isEmpty);
      expect(await db.select(db.trips).get(), isEmpty,
          reason: 'aucune ligne fantôme ne doit rester');
    });

    test('sans trajet orphelin, la réparation ne touche à rien', () async {
      final repo = container.read(tripRepositoryProvider);
      expect(await repo.recoverDanglingTrips(), 0);
    });
  });

  group('totaux de l historique', () {
    test('aucun trajet, aucun total', () async {
      final totals =
          await container.read(tripRepositoryProvider).watchTotals().first;
      expect(totals.count, 0);
      expect(totals.distanceM, 0);
      expect(totals.duration, Duration.zero);
    });

    test('les trajets clos sont additionnés', () async {
      final repo = container.read(tripRepositoryProvider);
      final base = DateTime.utc(2026, 7, 1, 8);

      for (var t = 0; t < 3; t++) {
        final start = base.add(Duration(days: t));
        final id = await repo.startTrip(start);
        for (var i = 0; i < 4; i++) {
          await repo.addPoint(
            id,
            GeoSample(
              lat: 48.85 + i * 0.002,
              lon: 2.29,
              accuracyM: 6,
              recordedAt: start.add(Duration(minutes: i * 5)),
            ),
          );
        }
        await repo.finishTrip(id, start.add(const Duration(minutes: 15)));
      }

      final totals = await repo.watchTotals().first;
      expect(totals.count, 3);
      // 3 trajets de ~667 m.
      expect(totals.distanceM, closeTo(2000, 60));
      expect(totals.duration, const Duration(minutes: 45));
    });

    test('un trajet non clos n entre pas dans les totaux', () async {
      final repo = container.read(tripRepositoryProvider);
      // Trajet en cours : le compter fausserait la durée cumulée, puisque
      // sa fin n existe pas encore.
      await repo.startTrip(DateTime.utc(2026, 7, 1));

      final totals = await repo.watchTotals().first;
      expect(totals.count, 0);
    });
  });

  group('restauration après suppression', () {
    test('un trajet supprimé revient avec tous ses points', () async {
      final repo = container.read(tripRepositoryProvider);
      final start = DateTime.utc(2026, 6, 1, 9);
      final id = await repo.startTrip(start);
      for (var i = 0; i < 5; i++) {
        await repo.addPoint(
          id,
          GeoSample(
            lat: 48.85 + i * 0.001,
            lon: 2.29,
            accuracyM: 6,
            recordedAt: start.add(Duration(minutes: i)),
            altitudeM: 40.0 + i,
          ),
        );
      }
      await repo.finishTrip(id, start.add(const Duration(minutes: 4)));

      final before = (await repo.watchTrips().first).single;
      final points = await repo.pointsOf(id);
      expect(points, hasLength(5));

      await repo.deleteTrip(id);
      expect(await repo.watchTrips().first, isEmpty);

      await repo.restoreTrip(
        startedAt: before.startedAt,
        endedAt: before.endedAt,
        distanceM: before.distanceM,
        points: points,
      );

      final after = (await repo.watchTrips().first).single;
      expect(after.distanceM, before.distanceM);
      expect(after.startedAt.isAtSameMomentAs(before.startedAt), isTrue);

      final restored = await repo.pointsOf(after.id);
      expect(restored, hasLength(5));
      // L'altitude et la précision doivent survivre : sans elles, le profil
      // et les statistiques du trajet restauré seraient faux.
      expect(restored.first.altitudeM, 40);
      expect(restored.last.altitudeM, 44);
      expect(restored.first.accuracyM, 6);
    });

    test('un repère supprimé se repose à l identique', () async {
      final repo = MarkerRepository(db);
      final at = DateTime.utc(2026, 6, 1, 10);
      final id = await repo.add(
        lat: 48.8584,
        lon: 2.2945,
        kind: MarkerKind.roadwork,
        note: 'Chantier jusqu en mai',
        at: at,
      );

      await repo.delete(id);
      expect(await repo.all(), isEmpty);

      await repo.add(
        lat: 48.8584,
        lon: 2.2945,
        kind: MarkerKind.roadwork,
        note: 'Chantier jusqu en mai',
        at: at,
      );

      final restored = (await repo.all()).single;
      expect(MarkerKind.fromId(restored.kind), MarkerKind.roadwork);
      expect(restored.note, 'Chantier jusqu en mai');
      // La date d origine est conservée, pas celle de la restauration.
      expect(restored.createdAt.isAtSameMomentAs(at), isTrue);
    });
  });

  group('repères personnels', () {
    test('posés, relus, supprimés', () async {
      final repo = MarkerRepository(db);
      final id = await repo.add(
        lat: 48.8584,
        lon: 2.2945,
        kind: MarkerKind.school,
        note: 'Sortie à 16h30',
        at: DateTime.utc(2026, 5, 1, 8),
      );

      final all = await repo.all();
      expect(all, hasLength(1));
      expect(MarkerKind.fromId(all.single.kind), MarkerKind.school);
      expect(all.single.note, 'Sortie à 16h30');

      await repo.delete(id);
      expect(await repo.all(), isEmpty);
    });

    test('un identifiant de catégorie inconnu ne perd pas le repère',
        () async {
      // Cas d une base écrite par une version plus récente.
      expect(MarkerKind.fromId('categorie_du_futur'), MarkerKind.hazard);
    });

    test('supprimer toutes les données emporte aussi les repères', () async {
      final repo = MarkerRepository(db);
      await repo.add(
        lat: 48.85,
        lon: 2.29,
        kind: MarkerKind.hazard,
        at: DateTime.utc(2026, 5, 1),
      );
      expect(await repo.all(), hasLength(1));

      await repo.deleteAll();
      expect(await repo.all(), isEmpty,
          reason: 'un repère est une position : la promesse RGPD le couvre');
    });
  });

  test('suppression totale : plus rien en base', () async {
    container.listen(trackingProvider, (_, __) {});
    await ctrl().enableLocation();
    await ctrl().startTrip();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await ctrl().stopTrip();

    await container.read(tripRepositoryProvider).deleteEverything();
    expect(await db.select(db.trips).get(), isEmpty);
    expect(await db.select(db.trackPoints).get(), isEmpty);
  });

  group('purge des reperes perimes', () {
    test('un signalement tres vieux est efface, pas seulement tu', () async {
      // MarkerKind.halfLife promettait cette peremption sans que rien ne
      // l applique : la base gonflait de signalements morts.
      final repo = container.read(markerRepositoryProvider);
      final vieux = DateTime.now().subtract(const Duration(hours: 6));
      await repo.add(
          lat: 48.85, lon: 2.29, kind: MarkerKind.police, at: vieux);

      expect(await repo.pruneStale(), 1);
      expect(await repo.watchAll().first, isEmpty);
    });

    test('un signalement recent survit', () async {
      final repo = container.read(markerRepositoryProvider);
      await repo.add(lat: 48.85, lon: 2.29, kind: MarkerKind.police);
      expect(await repo.pruneStale(), 0);
      expect(await repo.watchAll().first, hasLength(1));
    });

    test('une sortie d ecole ne se perime jamais', () async {
      final repo = container.read(markerRepositoryProvider);
      await repo.add(
        lat: 48.85,
        lon: 2.29,
        kind: MarkerKind.school,
        at: DateTime.now().subtract(const Duration(days: 3650)),
      );
      expect(await repo.pruneStale(), 0);
    });

    test('un repere personnel n est jamais efface par la purge', () async {
      // Stationnement et favori appartiennent a l utilisateur : les effacer
      // sans le lui dire serait lui prendre ce qu il a pose.
      final repo = container.read(markerRepositoryProvider);
      final vieux = DateTime.now().subtract(const Duration(days: 400));
      await repo.add(
          lat: 48.85, lon: 2.29, kind: MarkerKind.parking, at: vieux);
      await repo.add(
          lat: 48.86, lon: 2.29, kind: MarkerKind.favourite, at: vieux);

      expect(await repo.pruneStale(), 0);
      expect(await repo.watchAll().first, hasLength(2));
    });
  });

  group('confirmer et infirmer rafraichit la liste', () {
    test('confirmer fait re-emettre le flux des reperes', () async {
      // customStatement n avertit pas les stream queries de drift : sans
      // correction, la liste « Mes reperes » restait figee apres un
      // « Toujours la », le compteur de confiance ne bougeait pas a l ecran.
      final repo = container.read(markerRepositoryProvider);
      final id = await repo.add(
          lat: 48.85, lon: 2.29, kind: MarkerKind.accident);

      final emissions = <List<Marker>>[];
      final sub = repo.watchAll().listen(emissions.add);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      await repo.confirm(id);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();

      expect(emissions.length, greaterThanOrEqualTo(2),
          reason: 'le flux doit re-emettre apres une confirmation');
      expect(emissions.last.single.confirms, 1);
    });

    test('infirmer sans effacer fait aussi re-emettre', () async {
      final repo = container.read(markerRepositoryProvider);
      final id = await repo.add(
          lat: 48.85, lon: 2.29, kind: MarkerKind.accident);

      final emissions = <List<Marker>>[];
      final sub = repo.watchAll().listen(emissions.add);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Un seul dementi : le repere reste, mais denies passe a 1.
      await repo.deny(id);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();

      expect(emissions.length, greaterThanOrEqualTo(2));
      expect(emissions.last.single.denies, 1);
    });
  });

  group('confirmer et infirmer un repere', () {
    test('confirmer repousse la peremption', () async {
      // Sans cela, un chantier revu chaque jour s effacerait quand meme au
      // bout de sa demi-vie et il faudrait le reposer.
      final repo = container.read(markerRepositoryProvider);
      // Police : demi-vie de 45 min. Le seuil d effacement est atteint a
      // un peu plus de cinq demi-vies, soit ~230 min.
      final vieux = DateTime.now().subtract(const Duration(minutes: 300));
      final id = await repo.add(
          lat: 48.85, lon: 2.29, kind: MarkerKind.police, at: vieux);

      expect(await repo.pruneStale(), 1, reason: 'perime avant confirmation');

      final id2 = await repo.add(
          lat: 48.85, lon: 2.29, kind: MarkerKind.police, at: vieux);
      await repo.confirm(id2);
      expect(await repo.pruneStale(), 0,
          reason: 'confirme, donc de nouveau frais');
      expect(id, isNot(id2));
    });

    test('deux dementis effacent le repere, un seul ne suffit pas', () async {
      // Un seul appui pourrait etre une erreur de doigt en conduisant.
      final repo = container.read(markerRepositoryProvider);
      final id = await repo.add(
          lat: 48.85, lon: 2.29, kind: MarkerKind.accident);

      expect(await repo.deny(id), isFalse);
      expect(await repo.watchAll().first, hasLength(1));

      expect(await repo.deny(id), isTrue);
      expect(await repo.watchAll().first, isEmpty);
    });

    test('une confirmation annule un dementi', () async {
      final repo = container.read(markerRepositoryProvider);
      final id = await repo.add(
          lat: 48.85, lon: 2.29, kind: MarkerKind.accident);

      await repo.deny(id);
      await repo.confirm(id);
      expect(await repo.deny(id), isFalse,
          reason: 'la balance repart de zero');
      expect(await repo.watchAll().first, hasLength(1));
    });

    test('infirmer un repere deja efface ne plante pas', () async {
      final repo = container.read(markerRepositoryProvider);
      final id = await repo.add(
          lat: 48.85, lon: 2.29, kind: MarkerKind.accident);
      await repo.delete(id);
      expect(await repo.deny(id), isFalse);
    });
  });
}
