import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/features/map/map_controller.dart';
import 'package:gps_tracker/features/nav/nav_controller.dart';
import 'package:gps_tracker/features/nav/reroute_controller.dart';
import 'package:gps_tracker/features/nav/voice_service.dart';
import 'package:gps_tracker/providers.dart';
import 'package:gps_tracker/routing/routing_service.dart';

import 'support/scripted_location.dart';

/// Service de routage scénarisé : un trajet initial long et encombré (via
/// `routes`, comme au départ), puis un trajet frais bien plus rapide (via
/// `route`, comme les recalculs trafic). Compte les appels pour prouver le
/// throttle.
class _ScriptedRouting implements RoutingService {
  _ScriptedRouting(this.initial, this.fresh);

  final NavRoute initial;
  final NavRoute fresh;

  int routeCalls = 0;
  int routesCalls = 0;
  RouteOptions? lastRouteOptions;

  @override
  Future<NavRoute> route({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async {
    routeCalls++;
    lastRouteOptions = options;
    return fresh;
  }

  @override
  Future<List<NavRoute>> routes({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async {
    routesCalls++;
    return [initial];
  }
}

void main() {
  late ScriptedLocationService gps;
  late _ScriptedRouting routing;
  late ProviderContainer container;
  late AppDatabase db;

  // Trajet initial : ligne nord de 48,80 à 49,00 (~22 km), encombrée, 30 min.
  const initial = NavRoute(
    points: [RoutePoint(48.80, 2.20), RoutePoint(49.00, 2.20)],
    distanceM: 22240,
    duration: Duration(seconds: 1800),
    congestion: [
      CongestionSection(startIndex: 0, endIndex: 1, severity: 3),
    ],
  );
  // Trajet frais : nettement plus court (2 min).
  const fresh = NavRoute(
    points: [RoutePoint(48.80, 2.20), RoutePoint(49.00, 2.20)],
    distanceM: 11000,
    duration: Duration(seconds: 120),
  );

  const destination = RoutePoint(49.00, 2.20);

  void build({NavRoute? initialRoute}) {
    gps = ScriptedLocationService();
    routing = _ScriptedRouting(initialRoute ?? initial, fresh);
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        permissionFlowProvider.overrideWithValue(GrantedPermissionFlow()),
        locationServiceProvider.overrideWithValue(gps),
        routingServiceProvider.overrideWithValue(routing),
        voiceServiceProvider.overrideWithValue(RecordingVoiceService()),
      ],
    );
    container.listen(trackingProvider, (_, __) {});
    container.listen(navProvider, (_, __) {});
  }

  setUp(build);

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  // 5 ms : laisse le flux de position (broadcast) et les écritures drift se
  // propager — `Duration.zero` ne pompe pas assez de microtâches.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 5));

  void pushAt(double lat) => gps.push(
        GeoSample(
          lat: lat,
          lon: 2.20,
          accuracyM: 8,
          recordedAt: DateTime.utc(2026, 1, 1),
        ),
      );

  /// Amorce un guidage réel : position connue, itinéraire prêt, trajet en
  /// cours, contrôleur de recalcul actif.
  Future<void> startGuiding() async {
    await container.read(trackingProvider.notifier).enableLocation();
    pushAt(48.80);
    await settle();
    await container.read(navProvider.notifier).goTo(destination);
    await container.read(trackingProvider.notifier).startTrip();
    // Laisse l'état se stabiliser (comme en vrai, la position circule avant que
    // le bandeau n'apparaisse) avant de monter le contrôleur.
    await settle();
    // Monte le contrôleur : il se met à surveiller les positions.
    container.listen(rerouteControllerProvider, (_, __) {});
  }

  test('aucune requête avant 10 km parcourus', () async {
    await startGuiding();

    // Un premier point (fixe le départ de l'accumulateur), puis un petit saut.
    pushAt(48.81);
    await settle();
    pushAt(48.82); // ~1,1 km
    await settle();

    expect(routing.routeCalls, 0,
        reason: 'moins de 10 km parcourus : aucun appel de recalcul');
    expect(container.read(rerouteControllerProvider), isNull);
  });

  test('un détour plus rapide est proposé après 10 km, une seule requête',
      () async {
    await startGuiding();

    pushAt(48.81); // amorce l'accumulateur
    await settle();
    pushAt(48.93); // ~13 km d'un coup → dépasse le seuil de 10 km
    await settle();
    await settle();

    expect(routing.routeCalls, 1, reason: 'exactement un recalcul déclenché');
    final suggestion = container.read(rerouteControllerProvider);
    expect(suggestion, isNotNull);
    expect(suggestion!.secondsSaved, greaterThan(180));
    expect(identical(suggestion.route, fresh), isTrue);

    // Throttle : un nouveau point proche (<10 km, <5 min) ne relance rien.
    pushAt(48.94);
    await settle();
    await settle();
    expect(routing.routeCalls, 1,
        reason: 'ni 10 km ni 5 min depuis le dernier appel');
  });

  test('refuser efface la proposition et coupe les relances', () async {
    await startGuiding();

    pushAt(48.81);
    await settle();
    pushAt(48.93);
    await settle();
    await settle();
    expect(container.read(rerouteControllerProvider), isNotNull);

    container.read(rerouteControllerProvider.notifier).dismiss();
    expect(container.read(rerouteControllerProvider), isNull);

    // Même après un nouveau grand bond, rien n'est reproposé (délai de refus).
    pushAt(49.00);
    await settle();
    await settle();
    expect(routing.routeCalls, 1, reason: 'refus en cours : pas de relance');
    expect(container.read(rerouteControllerProvider), isNull);
  });

  test('accepter adopte le trajet frais comme itinéraire actif', () async {
    await startGuiding();

    pushAt(48.81);
    await settle();
    pushAt(48.93);
    await settle();
    await settle();
    expect(container.read(rerouteControllerProvider), isNotNull);

    container.read(rerouteControllerProvider.notifier).accept();

    final nav = container.read(navProvider);
    expect(nav, isA<NavRouteReady>());
    expect(identical((nav as NavRouteReady).route, fresh), isTrue);
    expect(container.read(rerouteControllerProvider), isNull);
  });

  test('sans encombrement devant, aucune requête même après 10 km', () async {
    // On reconstruit tout avec un trajet initial SANS aucune section encombrée.
    container.dispose();
    await db.close();
    build(
      initialRoute: NavRoute(
        points: initial.points,
        distanceM: initial.distanceM,
        duration: initial.duration,
      ),
    );

    await startGuiding();
    pushAt(48.81);
    await settle();
    pushAt(48.93);
    await settle();
    await settle();

    expect(routing.routeCalls, 0,
        reason: 'pas de bouchon devant : on n appelle pas TomTom');
    expect(container.read(rerouteControllerProvider), isNull);
  });
}
