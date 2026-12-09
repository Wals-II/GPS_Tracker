import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/location_state.dart';
import 'package:gps_tracker/core/reroute_cue.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/features/map/map_controller.dart';
import 'package:gps_tracker/features/nav/nav_controller.dart';
import 'package:gps_tracker/features/nav/voice_service.dart';
import 'package:gps_tracker/providers.dart';
import 'package:gps_tracker/routing/routing_service.dart';

import 'support/scripted_location.dart';

void main() {
  late ScriptedLocationService gps;
  late FakeRoutingService routing;
  late ProviderContainer container;
  late AppDatabase db;

  const destination = RoutePoint(48.87, 2.30);

  /// Certains tests reconstruisent le conteneur avec un service different :
  /// fermer l ancienne base evite une fuite signalee par drift.
  void build({FakeRoutingService? service}) {
    gps = ScriptedLocationService();
    routing = service ?? FakeRoutingService();
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        permissionFlowProvider.overrideWithValue(GrantedPermissionFlow()),
        locationServiceProvider.overrideWithValue(gps),
        routingServiceProvider.overrideWithValue(routing),
        // Sans cet override, `clear()` construirait la vraie synthèse
        // vocale : aucun moteur TTS n'existe dans flutter_test.
        voiceServiceProvider.overrideWithValue(RecordingVoiceService()),
      ],
    );
    container.listen(trackingProvider, (_, __) {});
    container.listen(navProvider, (_, __) {});
  }

  setUp(build);
  tearDown(() => container.dispose());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<void> haveFix() async {
    await container.read(trackingProvider.notifier).enableLocation();
    gps.push(
      GeoSample(
        lat: 48.85,
        lon: 2.29,
        accuracyM: 8,
        recordedAt: DateTime.utc(2026, 1, 1),
      ),
    );
    await settle();
  }

  test('au départ, aucune navigation', () {
    expect(container.read(navProvider), isA<NavIdle>());
  });

  test('sans position connue, aucun calcul n est lancé', () async {
    await container.read(navProvider.notifier).goTo(destination);

    expect(container.read(navProvider), isA<NavIdle>());
    expect(routing.calls, 0,
        reason: 'inutile d interroger le serveur sans point de départ');
  });

  test('avec une position, l itinéraire est calculé et prêt', () async {
    await haveFix();
    await container.read(navProvider.notifier).goTo(destination);

    final state = container.read(navProvider);
    expect(state, isA<NavRouteReady>());
    expect((state as NavRouteReady).route.isEmpty, isFalse);
    expect(state.destination.lat, 48.87);
    expect(routing.calls, 1);
  });

  test('ajouter une étape recalcule en passant par elle', () async {
    await haveFix();
    await container.read(navProvider.notifier).goTo(destination);
    expect(routing.lastVia, isEmpty);

    await container.read(navProvider.notifier).addStop(const RoutePoint(48.86, 2.305));
    await settle();

    expect(routing.calls, 2, reason: 'un recalcul pour intégrer l étape');
    expect(routing.lastVia, hasLength(1));
    expect(routing.lastVia!.first.lat, 48.86);
  });

  test('une nouvelle destination oublie les étapes précédentes', () async {
    await haveFix();
    await container.read(navProvider.notifier).goTo(destination);
    await container.read(navProvider.notifier).addStop(const RoutePoint(48.86, 2.305));
    await settle();

    await container.read(navProvider.notifier)
        .goTo(const RoutePoint(48.90, 2.35), via: const []);
    await settle();
    expect(routing.lastVia, isEmpty, reason: 'trajet neuf, étapes remises à zéro');
  });

  test('une panne réseau produit un état d échec lisible', () async {
    build(
      service: FakeRoutingService(
        error: const RoutingFailure(RoutingFailureKind.offline),
      ),
    );
    await haveFix();
    await container.read(navProvider.notifier).goTo(destination);

    final state = container.read(navProvider);
    expect(state, isA<NavFailed>());
    expect((state as NavFailed).failure.message, contains('connexion'));
    // La destination est conservée : l utilisateur peut réessayer.
    expect(state.destination.lat, 48.87);
  });

  test('changer une option recalcule immédiatement', () async {
    await haveFix();
    await container.read(navProvider.notifier).goTo(destination);
    expect(routing.calls, 1);
    expect(routing.lastOptions?.avoidTolls, isFalse);

    container.read(routeOptionsProvider.notifier).state =
        const RouteOptions(avoidTolls: true);
    await settle();
    await settle();

    expect(routing.calls, 2, reason: 'sinon cocher l option ne fait rien');
    expect(routing.lastOptions?.avoidTolls, isTrue);
  });

  test('changer une option sans destination ne déclenche rien', () async {
    await haveFix();
    container.read(routeOptionsProvider.notifier).state =
        const RouteOptions(avoidHighways: true);
    await settle();

    expect(routing.calls, 0);
    expect(container.read(navProvider), isA<NavIdle>());
  });

  test('effacer revient à l état de veille', () async {
    await haveFix();
    await container.read(navProvider.notifier).goTo(destination);
    expect(container.read(navProvider), isA<NavRouteReady>());

    container.read(navProvider.notifier).clear();
    expect(container.read(navProvider), isA<NavIdle>());

    // Et une option modifiée après effacement ne relance rien.
    container.read(routeOptionsProvider.notifier).state =
        const RouteOptions(preferShortest: true);
    await settle();
    expect(routing.calls, 1);
  });

  test('effacer pendant le calcul empêche l écrasement du résultat', () async {
    build(
      service: FakeRoutingService(
        delay: const Duration(milliseconds: 50),
      ),
    );
    await haveFix();

    final pending = container.read(navProvider.notifier).goTo(destination);
    expect(container.read(navProvider), isA<NavComputing>());

    container.read(navProvider.notifier).clear();
    await pending;

    expect(container.read(navProvider), isA<NavIdle>(),
        reason: 'un calcul abandonné ne doit pas ressurgir à l écran');
  });

  test('le profil choisi est transmis au moteur', () async {
    await haveFix();
    container.read(routeOptionsProvider.notifier).state =
        const RouteOptions(profile: RouteProfile.bicycle);
    await settle();

    await container.read(navProvider.notifier).goTo(destination);
    expect(routing.lastOptions?.profile, RouteProfile.bicycle);
  });

  test('la navigation n interfère pas avec l enregistrement', () async {
    await haveFix();
    await container.read(trackingProvider.notifier).startTrip();
    final tripId = container.read(trackingProvider).activeTripId;

    await container.read(navProvider.notifier).goTo(destination);

    expect(container.read(trackingProvider).activeTripId, tripId,
        reason: 'calculer un itinéraire ne doit pas toucher au trajet');
    expect(container.read(trackingProvider).status, LocationStatus.ready);
  });

  group('recalcul quand on se trompe de chemin', () {
    /// Pousse une position, puis laisse la boucle d avancement tourner.
    Future<void> moveTo(double lat, double lon, {double accuracy = 8}) async {
      gps.push(
        GeoSample(
          lat: lat,
          lon: lon,
          accuracyM: accuracy,
          recordedAt: DateTime.utc(2026, 1, 1),
        ),
      );
      await settle();
      // Riverpod ne remet ses auditeurs a jour qu a la lecture suivante.
      // Sans cette lecture, l avancement n est pas encore calcule au moment
      // ou le test verifie, et le recalcul semble absent alors qu il vient
      // simplement plus tard. L interface, elle, lit en permanence.
      container.read(navProvider);
    }

    test('trois positions hors du trace declenchent un recalcul', () async {
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      expect(container.read(navProvider), isA<NavRouteReady>());
      final afterFirstRoute = routing.calls;

      // Le trace va de 48.85,2.29 vers 48.87,2.30. Ces points s en ecartent
      // d environ un kilometre, tres au-dela du seuil de 48 m.
      await moveTo(48.86, 2.28);
      expect(routing.calls, afterFirstRoute,
          reason: 'un point isole peut etre du bruit GPS');

      await moveTo(48.861, 2.28);
      expect(routing.calls, afterFirstRoute, reason: 'deux non plus');

      await moveTo(48.862, 2.28);
      expect(routing.calls, greaterThan(afterFirstRoute),
          reason: 'trois points consecutifs hors du trace sont une erreur '
              'de chemin, pas du bruit');
    });

    test('rester sur le trace ne declenche aucun recalcul', () async {
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      final afterFirstRoute = routing.calls;

      // Points pris sur la ligne droite entre depart et arrivee.
      await moveTo(48.855, 2.2925);
      await moveTo(48.860, 2.2950);
      await moveTo(48.865, 2.2975);

      expect(routing.calls, afterFirstRoute,
          reason: 'recalculer sans raison gaspille le quota du serveur et '
              'fait clignoter l itineraire affiche');
    });

    test('une position tres imprecise ne passe pas pour une erreur', () async {
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      final afterFirstRoute = routing.calls;

      // Meme ecart que le premier test, mais avec une incertitude de 800 m :
      // on ne sait pas ou on est, donc on ne conclut rien.
      await moveTo(48.86, 2.28, accuracy: 800);
      await moveTo(48.861, 2.28, accuracy: 800);
      await moveTo(48.862, 2.28, accuracy: 800);

      expect(routing.calls, afterFirstRoute);
    });

    test('l ancien trace reste affiche pendant le recalcul', () async {
      // Vider l ecran pendant le calcul laisserait le conducteur sans rien
      // au moment exact ou il est perdu.
      build(service: FakeRoutingService(delay: const Duration(seconds: 1)));
      await haveFix();
      unawaited(container.read(navProvider.notifier).goTo(destination));
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(container.read(navProvider), isA<NavRouteReady>());

      await moveTo(48.86, 2.28);
      await moveTo(48.861, 2.28);
      await moveTo(48.862, 2.28);

      final state = container.read(navProvider);
      expect(state, isA<NavRouteReady>(),
          reason: 'l itineraire ne doit pas disparaitre pendant le recalcul');
      expect((state as NavRouteReady).recomputing, isTrue);
    });
  });


  group('reessai automatique', () {
    test('une saturation se rattrape sans rien demander', () async {
      // Sans cela, le conducteur doit appuyer lui-meme sur Reessayer en
      // roulant, ce qu une app de navigation ne devrait jamais demander.
      final flaky = _SaturatedOnceRoutingService();
      build(service: flaky);
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();

      expect(flaky.calls, 2, reason: 'un rattrapage, pas zero');
      expect(container.read(navProvider), isA<NavRouteReady>());
    });

    test('une saturation persistante rend la main', () async {
      // Un serveur sature plusieurs secondes de suite est en incident :
      // insister en silence laisserait rouler a l aveugle.
      final dead = FakeRoutingService(
        error: const RoutingFailure(RoutingFailureKind.rateLimited),
      );
      build(service: dead);
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();

      expect(dead.calls, 2, reason: 'deux essais au total, pas une boucle');
      expect(container.read(navProvider), isA<NavFailed>());
    });

    test('une absence de chemin ne se reessaie pas', () async {
      final none = FakeRoutingService(
        error: const RoutingFailure(RoutingFailureKind.noRoute),
      );
      build(service: none);
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      expect(none.calls, 1);
    });
  });

  group('choix d un autre itineraire', () {
    NavRoute other() => const NavRoute(
          points: [RoutePoint(48.85, 2.29), RoutePoint(48.88, 2.35)],
          maneuvers: [],
          distanceM: 24000,
          duration: Duration(minutes: 65),
          hasTolls: true,
        );

    test('les alternatives arrivent avec l itineraire principal', () async {
      final alt = other();
      build(service: FakeRoutingService()..alternatives = [alt]);
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();

      final state = container.read(navProvider) as NavRouteReady;
      expect(state.alternatives, hasLength(1));
      expect(state.alternatives.single.distanceM, 24000);
    });

    test('en choisir une ne relance aucun calcul', () async {
      // Elles viennent de la reponse initiale : changer de chemin ne doit
      // rien couter a un serveur limite a une requete par seconde.
      final alt = other();
      build(service: FakeRoutingService()..alternatives = [alt]);
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      final avant = routing.calls;

      container.read(navProvider.notifier).chooseAlternative(alt);
      await settle();

      expect(routing.calls, avant);
      final state = container.read(navProvider) as NavRouteReady;
      expect(state.route.distanceM, 24000);
    });

    test('l ancien itineraire reste proposable', () async {
      final alt = other();
      build(service: FakeRoutingService()..alternatives = [alt]);
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      final principal = (container.read(navProvider) as NavRouteReady).route;

      container.read(navProvider.notifier).chooseAlternative(alt);
      await settle();

      final state = container.read(navProvider) as NavRouteReady;
      expect(state.alternatives, contains(principal));
    });

    test('rechoisir le chemin courant ne fait rien', () async {
      build(service: FakeRoutingService()..alternatives = [other()]);
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      final avant = container.read(navProvider) as NavRouteReady;

      container.read(navProvider.notifier).chooseAlternative(avant.route);
      await settle();

      final apres = container.read(navProvider) as NavRouteReady;
      expect(identical(apres.route, avant.route), isTrue);
      expect(apres.alternatives, hasLength(1));
    });
  });

  group('choix avec/sans péage au départ', () {
    test('si le plus rapide a un péage, un sans-péage est garanti', () async {
      // Le moteur ne propose ici AUCUNE alternative générique et son meilleur
      // trajet passe par un péage : sans garantie, le conducteur n'aurait pas
      // le choix. On doit donc lancer une requête de plus, sans péage.
      build(service: TollAwareRouting());
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();

      final state = container.read(navProvider) as NavRouteReady;
      expect(state.route.hasTolls, isTrue,
          reason: 'le plus rapide reste actif par défaut');
      expect(state.alternatives, hasLength(1));
      expect(state.alternatives.single.hasTolls, isFalse,
          reason: 'la variante sans péage, proposée avant de partir');
      expect(routing.calls, 2,
          reason: 'une requête de plus, explicitement sans péage');
    });

    test('si le plus rapide est déjà sans péage, aucune requête de plus',
        () async {
      // straightLine du faux service n'a pas de péage : inutile d'en demander
      // une variante.
      build();
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      expect(routing.calls, 1);
    });

    test('un recalcul en cours de route ne rouvre pas le choix de péage',
        () async {
      // Deuxième goTo depuis un NavRouteReady (recalcul) : requête unique, on
      // ne relance pas la variante sans péage au conducteur qui roule.
      build(service: TollAwareRouting());
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      final avant = routing.calls; // 2 (rapide + sans-péage)

      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      expect(routing.calls, avant + 1, reason: 'un seul appel au recalcul');
    });
  });

  group('echec de recalcul', () {
    /// Moteur qui reussit le premier calcul puis tombe en panne : c est la
    /// coupure reseau qui survient pendant une sortie de route.
    Future<void> moveTo(double lat, double lon) async {
      gps.push(
        GeoSample(
          lat: lat,
          lon: lon,
          accuracyM: 8,
          recordedAt: DateTime.utc(2026, 1, 1),
        ),
      );
      await settle();
      container.read(navProvider);
    }

    test('une panne pendant le recalcul n efface pas l itineraire', () async {
      // Defaut reel : le catch passait en NavFailed meme quand un trace
      // existait, donc une coupure reseau pendant une sortie de route
      // effacait l itineraire au moment ou le conducteur en avait le plus
      // besoin.
      build(service: _FlakyRoutingService());
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      expect(container.read(navProvider), isA<NavRouteReady>());

      await moveTo(48.86, 2.28);
      await moveTo(48.861, 2.28);
      await moveTo(48.862, 2.28);
      await settle();

      final state = container.read(navProvider);
      expect(state, isA<NavRouteReady>(),
          reason: 'le trace doit rester affiche');
      expect((state as NavRouteReady).recomputing, isFalse,
          reason: 'plus aucun calcul en cours : ne pas laisser le bandeau');
      expect(state.failure, isNotNull,
          reason: 'l echec doit rester lisible a l ecran');
    });

    test('sans itineraire abouti, l echec reste un etat d echec', () async {
      build(
        service: FakeRoutingService(
          error: const RoutingFailure(RoutingFailureKind.offline),
        ),
      );
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);

      expect(container.read(navProvider), isA<NavFailed>());
    });
  });


  group('le recalcul se dit', () {
    Future<void> moveOff() async {
      for (final lat in [48.86, 48.861, 48.862]) {
        gps.push(GeoSample(
          lat: lat,
          lon: 2.28,
          accuracyM: 8,
          recordedAt: DateTime.utc(2026, 1, 1),
        ));
        await settle();
        container.read(navProvider);
      }
    }

    test('sortir de l itineraire declenche une annonce', () async {
      // Sans elle, le conducteur qui vient de rater sa sortie continue de
      // lire une instruction devenue fausse sans savoir si l app a compris.
      final voice = RecordingVoiceService();
      build();
      container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        permissionFlowProvider.overrideWithValue(GrantedPermissionFlow()),
        locationServiceProvider.overrideWithValue(gps),
        routingServiceProvider.overrideWithValue(routing),
        voiceServiceProvider.overrideWithValue(voice),
      ]);
      container.listen(trackingProvider, (_, __) {});
      container.listen(navProvider, (_, __) {});

      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      voice.spoken.clear();

      await moveOff();
      expect(voice.spoken, contains(kRerouteStartedCue));
    });

    test('rester sur le trace ne fait rien dire', () async {
      final voice = RecordingVoiceService();
      build();
      container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        permissionFlowProvider.overrideWithValue(GrantedPermissionFlow()),
        locationServiceProvider.overrideWithValue(gps),
        routingServiceProvider.overrideWithValue(routing),
        voiceServiceProvider.overrideWithValue(voice),
      ]);
      container.listen(trackingProvider, (_, __) {});
      container.listen(navProvider, (_, __) {});

      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();
      voice.spoken.clear();

      for (final p in [(48.855, 2.2925), (48.860, 2.2950)]) {
        gps.push(GeoSample(
          lat: p.$1,
          lon: p.$2,
          accuracyM: 8,
          recordedAt: DateTime.utc(2026, 1, 1),
        ));
        await settle();
        container.read(navProvider);
      }
      expect(voice.spoken, isNot(contains(kRerouteStartedCue)));
    });
  });

  group('indicateur de recalcul', () {
    Future<void> moveTo(double lat, double lon) async {
      gps.push(
        GeoSample(
          lat: lat,
          lon: lon,
          accuracyM: 8,
          recordedAt: DateTime.utc(2026, 1, 1),
        ),
      );
      await settle();
      container.read(navProvider);
    }

    test('rejoindre le trace eteint l indicateur de recalcul', () async {
      // Defaut reel : seul `goTo` remettait `recomputing` a faux, en
      // remplacant tout l etat. Si le vehicule rejoignait la route avant la
      // reponse — ou si celle-ci n arrivait jamais — le bandeau
      // « Recalcul… » restait affiche indefiniment.
      build(service: _HangingRoutingService());
      await haveFix();
      await container.read(navProvider.notifier).goTo(destination);
      await settle();

      await moveTo(48.86, 2.28);
      await moveTo(48.861, 2.28);
      await moveTo(48.862, 2.28);
      await settle();

      // Le recalcul est parti et ne reviendra pas : sans lui, rien ne
      // remet le drapeau a faux.
      expect((container.read(navProvider) as NavRouteReady).recomputing,
          isTrue);

      // Retour sur le trace.
      await moveTo(48.855, 2.2925);
      await settle();

      final state = container.read(navProvider) as NavRouteReady;
      expect(state.recomputing, isFalse,
          reason: 'l indicateur doit retomber des qu on est revenu sur la '
              'route');
    });
  });

}

/// Moteur qui reussit une fois puis tombe en panne.
class _FlakyRoutingService extends FakeRoutingService {
  @override
  Future<NavRoute> route({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async {
    final first =
        await super.route(from: from, to: to, via: via, options: options);
    if (calls > 1) throw const RoutingFailure(RoutingFailureKind.offline);
    return first;
  }
}

/// Moteur dont le second calcul ne repond jamais : la requete partie en zone
/// blanche qui reste en vol indefiniment.
class _HangingRoutingService extends FakeRoutingService {
  @override
  Future<NavRoute> route({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async {
    final first =
        await super.route(from: from, to: to, via: via, options: options);
    if (calls > 1) return Completer<NavRoute>().future;
    return first;
  }
}

/// Sature une fois, puis repond normalement. Reproduit le 429 ponctuel du
/// serveur public, limite a environ une requete par seconde.
class _SaturatedOnceRoutingService extends FakeRoutingService {
  @override
  Future<NavRoute> route({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async {
    final n = calls + 1;
    if (n == 1) {
      calls = n;
      throw const RoutingFailure(RoutingFailureKind.rateLimited);
    }
    return super.route(from: from, to: to, via: via, options: options);
  }
}

/// Faux service sensible au péage : son meilleur trajet passe par un péage,
/// et il ne rend une variante sans péage que si on la demande explicitement
/// (`avoidTolls`). Sert à prouver le choix « avec/sans péage » avant départ.
class TollAwareRouting extends FakeRoutingService {
  static const _toll = NavRoute(
    points: [RoutePoint(48.85, 2.29), RoutePoint(48.87, 2.30)],
    maneuvers: [],
    distanceM: 20000,
    duration: Duration(minutes: 45),
    hasTolls: true,
  );
  static const _free = NavRoute(
    points: [RoutePoint(48.85, 2.29), RoutePoint(48.90, 2.33)],
    maneuvers: [],
    distanceM: 30000,
    duration: Duration(minutes: 70),
    hasTolls: false,
  );

  @override
  Future<NavRoute> route({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async {
    calls++;
    lastOptions = options;
    lastVia = via;
    return options.avoidTolls ? _free : _toll;
  }
}
