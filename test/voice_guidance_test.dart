import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/sound_mode.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/features/map/map_controller.dart';
import 'package:gps_tracker/features/nav/nav_controller.dart';
import 'package:gps_tracker/features/nav/voice_service.dart';
import 'package:gps_tracker/providers.dart';
import 'package:gps_tracker/routing/routing_service.dart';

import 'support/scripted_location.dart';

/// Itinéraire droit vers le nord, avec une manœuvre à 2,2 km du départ.
///
/// La première branche doit dépasser 1200 m — le palier « 1 km » plus sa
/// marge de 20 % — sans quoi la première annonce partirait dès le départ et
/// le test ne vérifierait rien.
NavRoute northRoute() => const NavRoute(
      points: [
        RoutePoint(48.8500, 2.2900),
        RoutePoint(48.8700, 2.2900), // ~2224 m plus loin
        RoutePoint(48.8800, 2.2900),
      ],
      distanceM: 3336,
      duration: Duration(minutes: 5),
      maneuvers: [
        Maneuver(
          instruction: 'Continuez au nord.',
          distanceM: 2224,
          duration: Duration(minutes: 3),
        ),
        Maneuver(
          instruction: 'Tournez à droite.',
          verbalInstruction: 'Tournez à droite dans 300 mètres.',
          distanceM: 1112,
          duration: Duration(minutes: 2),
          beginPointIndex: 1,
        ),
      ],
    );

void main() {
  late ScriptedLocationService gps;
  late RecordingVoiceService voice;
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    gps = ScriptedLocationService();
    voice = RecordingVoiceService();
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        permissionFlowProvider.overrideWithValue(GrantedPermissionFlow()),
        locationServiceProvider.overrideWithValue(gps),
        routingServiceProvider
            .overrideWithValue(FakeRoutingService(result: northRoute())),
        voiceServiceProvider.overrideWithValue(voice),
      ],
    );
    container.listen(trackingProvider, (_, __) {});
    container.listen(navProvider, (_, __) {});
    addTearDown(container.dispose);
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  /// Pousse une position sur l'axe de l'itinéraire.
  Future<void> moveTo(double lat) async {
    gps.push(
      GeoSample(
        lat: lat,
        lon: 2.2900,
        accuracyM: 8,
        recordedAt: DateTime.utc(2026, 1, 1),
        speedMps: 15,
      ),
    );
    await settle();
    await settle();
  }

  Future<void> startNav() async {
    await container.read(trackingProvider.notifier).enableLocation();
    await moveTo(48.8500);
    await container
        .read(navProvider.notifier)
        .goTo(const RoutePoint(48.8800, 2.2900));
    await settle();
  }

  test('aucune annonce tant que la manœuvre est loin', () async {
    await startNav();
    await moveTo(48.8505); // il reste ~2168 m : au-delà de tout palier
    expect(voice.spoken, isEmpty, reason: 'trop tôt pour annoncer');
  });

  test('annonce au palier du kilomètre, puis à 300 m, puis au virage',
      () async {
    await startNav();

    await moveTo(48.8595); // ~1167 m : dans le palier « 1 km » + marge
    expect(voice.spoken, hasLength(1));
    expect(voice.spoken.single, contains('droite'));

    await moveTo(48.8673); // ~300 m
    expect(voice.spoken, hasLength(2));

    await moveTo(48.8697); // ~33 m
    expect(voice.spoken, hasLength(3));
    // Au virage, « maintenant » remplace la distance.
    expect(voice.spoken.last, 'Tournez à droite maintenant.');
  });

  test('une même manœuvre n est pas réannoncée à chaque position', () async {
    await startNav();
    await moveTo(48.8595);
    expect(voice.spoken, hasLength(1));

    // Cinq positions supplémentaires dans le même palier : silence.
    for (final lat in [48.8597, 48.8599, 48.8601, 48.8603, 48.8605]) {
      await moveTo(lat);
    }
    expect(voice.spoken, hasLength(1),
        reason: 'répéter la même phrase chaque seconde rend la voix inutile');
  });

  test('couper le son fait taire les annonces', () async {
    await startNav();
    container.read(soundModeProvider.notifier).state = SoundMode.silent;

    await moveTo(48.8595);
    await moveTo(48.8673);
    expect(voice.spoken, isEmpty);
  });

  test('réactiver le son reprend aux paliers suivants', () async {
    await startNav();
    container.read(soundModeProvider.notifier).state = SoundMode.silent;
    await moveTo(48.8595);
    expect(voice.spoken, isEmpty);

    container.read(soundModeProvider.notifier).state = SoundMode.voice;
    await moveTo(48.8673);
    expect(voice.spoken, hasLength(1));
  });

  test('effacer l itinéraire coupe la parole en cours', () async {
    await startNav();
    await moveTo(48.8595);
    expect(voice.spoken, hasLength(1));

    container.read(navProvider.notifier).clear();
    await settle();

    expect(voice.stops, greaterThan(0),
        reason: 'une annonce ne doit pas continuer après annulation');
  });

  test('un nouvel itinéraire réarme toutes les annonces', () async {
    await startNav();
    await moveTo(48.8595);
    expect(voice.spoken, hasLength(1));

    // Recalcul : les paliers déjà franchis doivent pouvoir être redits.
    await container
        .read(navProvider.notifier)
        .goTo(const RoutePoint(48.8800, 2.2900));
    await settle();
    await moveTo(48.8595);

    expect(voice.spoken, hasLength(2));
  });
}
