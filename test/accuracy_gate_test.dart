import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/location_state.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/features/map/map_controller.dart';
import 'package:gps_tracker/location/location_service.dart';
import 'package:gps_tracker/location/permission_flow.dart';
import 'package:gps_tracker/providers.dart';

/// Source pilotée à la main : on injecte exactement les fixes qu'on veut.
class _ScriptedLocationService implements LocationService {
  final _controller = StreamController<GeoSample>.broadcast();

  void push(GeoSample s) => _controller.add(s);

  @override
  Stream<GeoSample> watch({bool background = false}) => _controller.stream;

  @override
  Future<GeoSample> current() => _controller.stream.first;
}

class _GrantedPermissionFlow implements PermissionFlow {
  @override
  Future<LocationStatus> request() async => LocationStatus.ready;
  @override
  Future<void> openSystemSettings() async {}
  @override
  Future<void> openLocationSettings() async {}
}

GeoSample fix(double lat, double accuracy, {int second = 0}) => GeoSample(
      lat: lat,
      lon: 2.0,
      accuracyM: accuracy,
      recordedAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: second)),
    );

void main() {
  late _ScriptedLocationService gps;
  late ProviderContainer container;
  late AppDatabase db;

  setUp(() {
    gps = _ScriptedLocationService();
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        permissionFlowProvider.overrideWithValue(_GrantedPermissionFlow()),
        locationServiceProvider.overrideWithValue(gps),
      ],
    );
    container.listen(trackingProvider, (_, __) {});
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> start() async {
    await container.read(trackingProvider.notifier).enableLocation();
  }

  /// Laisse le stream livrer l'événement.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('le premier fix est accepté même mauvais : mieux que rien', () async {
    await start();
    gps.push(fix(48.0, 3000));
    await settle();

    expect(container.read(trackingProvider).last?.lat, 48.0);
    expect(container.read(trackingProvider).status,
        LocationStatus.lowAccuracy);
  });

  test('un fix catastrophique ne déplace pas une position déjà bonne',
      () async {
    await start();
    gps.push(fix(48.0, 8, second: 0));
    await settle();
    expect(container.read(trackingProvider).last?.lat, 48.0);

    // Saut à 3 km de précision : c'est le bug qui envoyait le marqueur ailleurs.
    gps.push(fix(49.5, 3000, second: 5));
    await settle();

    expect(container.read(trackingProvider).last?.lat, 48.0,
        reason: 'la position doit rester sur le bon fix');
    expect(container.read(trackingProvider).status,
        LocationStatus.lowAccuracy,
        reason: 'mais l utilisateur doit être averti');
  });

  test('un mauvais fix qui améliore le précédent est accepté', () async {
    await start();
    gps.push(fix(48.0, 3000, second: 0));
    await settle();

    gps.push(fix(48.2, 200, second: 5));
    await settle();

    expect(container.read(trackingProvider).last?.lat, 48.2);
  });

  test('après 30 s sans mieux, on accepte quand même un mauvais fix',
      () async {
    await start();
    gps.push(fix(48.0, 8, second: 0));
    await settle();

    // Position périmée : garder un point vieux d une minute est pire.
    gps.push(fix(49.5, 3000, second: 45));
    await settle();

    expect(container.read(trackingProvider).last?.lat, 49.5);
  });

  // Bug observé en direct sur Windows : le GPS Wi-Fi donnait ±202 m, le
  // garde-fou d'affichage bloquait aussi l'enregistrement, et le trajet se
  // fermait avec zéro point.
  test('un fix imprécis est enregistré même s il ne bouge pas le marqueur',
      () async {
    await start();
    gps.push(fix(48.0, 8, second: 0));
    await settle();

    await container.read(trackingProvider.notifier).startTrip();

    for (var i = 1; i <= 4; i++) {
      gps.push(fix(48.0 + i * 0.01, 202, second: i));
      await settle();
    }

    final state = container.read(trackingProvider);
    // 1 point d amorcage (la position au demarrage) + 4 pousses ensuite :
    // un trajet demarre a l arret doit au moins savoir d ou il part.
    expect(state.track.length, 5,
        reason: 'les points imprécis doivent quand même être enregistrés');
    expect(state.track.first.lat, 48.0, reason: 'amorcé au point de départ');
    expect(state.last?.lat, 48.0,
        reason: 'mais le marqueur ne doit pas sauter');

    await container.read(trackingProvider.notifier).stopTrip();
    final trips = await container.read(tripRepositoryProvider).watchTrips().first;
    expect(trips.length, 1, reason: 'le trajet ne doit pas être vide');
    expect(trips.single.distanceM, 0,
        reason: 'des points à ±202 m ne mesurent aucune distance fiable');
  });

  group('régressions trouvées par l audit', () {
    test('deux appuis rapprochés ne créent qu un seul trajet', () async {
      await start();
      gps.push(fix(48.0, 8));
      await settle();

      final ctrl = container.read(trackingProvider.notifier);
      // Le garde sur state.isRecording seul laissait passer les deux : il
      // n est vrai qu APRES l await de startTrip.
      await Future.wait([ctrl.startTrip(), ctrl.startTrip()]);

      expect(await db.select(db.trips).get(), hasLength(1),
          reason: 'un second trajet resterait ouvert à jamais');
    });

    test('un échantillon en vol pendant stopTrip ne viole pas la clé',
        () async {
      await start();
      gps.push(fix(48.0, 8, second: 0));
      await settle();

      final ctrl = container.read(trackingProvider.notifier);
      await ctrl.startTrip();
      gps.push(fix(48.001, 8, second: 1));
      await settle();

      // Arrêt et nouvel échantillon dans le même tour : le point ne doit
      // pas s insérer dans un trajet déjà figé (ou déjà supprimé).
      final stopping = ctrl.stopTrip();
      gps.push(fix(48.002, 8, second: 2));
      await stopping;
      await settle();

      expect(container.read(trackingProvider).isRecording, isFalse);
      final trips = await container.read(tripRepositoryProvider)
          .watchTrips()
          .first;
      expect(trips, hasLength(1));
    });

    test('couper le mode démo oublie la position fictive', () async {
      // Sans clearLast, le point fictif restait affiché après la bascule,
      // et le bandeau MODE DÉMO disparaissait : position fausse présentée
      // comme vraie.
      // La source doit RÉELLEMENT dépendre du mode démo, sinon le listener
      // du contrôleur ne se déclenche jamais et le test ne teste rien.
      final realGps = _ScriptedLocationService();
      final demo = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          permissionFlowProvider.overrideWithValue(_GrantedPermissionFlow()),
          locationServiceProvider.overrideWith(
            (ref) => ref.watch(demoModeProvider) ? gps : realGps,
          ),
        ],
      );
      demo.read(demoModeProvider.notifier).state = true;
      addTearDown(demo.dispose);
      demo.listen(trackingProvider, (_, __) {});

      await demo.read(trackingProvider.notifier).enableLocation();
      gps.push(fix(48.8584, 8));
      await settle();
      expect(demo.read(trackingProvider).last, isNotNull);

      demo.read(demoModeProvider.notifier).state = false;
      await settle();
      await settle();

      expect(demo.read(trackingProvider).last, isNull,
          reason: 'la position démo ne doit pas survivre à la bascule');
    });
  });

  test('un bon fix repasse le statut à prêt', () async {
    await start();
    gps.push(fix(48.0, 3000, second: 0));
    await settle();
    expect(container.read(trackingProvider).status,
        LocationStatus.lowAccuracy);

    gps.push(fix(48.0001, 6, second: 5));
    await settle();
    expect(container.read(trackingProvider).status, LocationStatus.ready);
  });

  group('sauts de position impossibles', () {
    test('un rebond de 200 m en une seconde ne déplace pas le marqueur',
        () async {
      // Défaut réel : le garde-fou ne regardait que la précision annoncée.
      // Un rebond urbain annoncé à ±10 m passait donc pour une vraie
      // position, et le marqueur sautait dans la rue d à côté.
      await start();
      gps.push(fix(48.0, 8, second: 0));
      await settle();

      gps.push(GeoSample(
        lat: 48.0018,
        lon: 2.0,
        accuracyM: 10,
        recordedAt: DateTime.utc(2026, 1, 1, 0, 0, 1),
      ));
      await settle();

      expect(container.read(trackingProvider).last?.lat, 48.0,
          reason: '200 m en 1 s, soit 720 km/h : ce n est pas un déplacement');
    });

    test('un déplacement routier normal est accepté', () async {
      // L autre moitié du garde-fou : il ne doit pas bloquer une voiture.
      await start();
      gps.push(fix(48.0, 8, second: 0));
      await settle();

      gps.push(GeoSample(
        lat: 48.0003,
        lon: 2.0,
        accuracyM: 10,
        recordedAt: DateTime.utc(2026, 1, 1, 0, 0, 1),
      ));
      await settle();

      expect(container.read(trackingProvider).last?.lat, 48.0003);
    });
  });

}
