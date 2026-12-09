import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/app.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/features/map/map_controller.dart';
import 'package:gps_tracker/features/map/map_screen.dart';
import 'package:gps_tracker/features/nav/nav_controller.dart';
import 'package:gps_tracker/providers.dart';
import 'package:gps_tracker/core/place.dart';
import 'package:gps_tracker/routing/geocoding_service.dart';
import 'package:gps_tracker/routing/routing_service.dart';

import 'support/scripted_location.dart';

/// Tests d'écran de la carte.
///
/// Ils existent parce que trois régressions successives ont échappé à 99
/// tests unitaires : le bouton d'options d'itinéraire disparaissait en
/// navigation, la vue navigation ne s'activait jamais sans nouveau fix, et
/// les cartes de manœuvre survivaient à l'arrêt du trajet. Aucune de ces
/// fautes n'est visible ailleurs que dans l'arbre de widgets.
void main() {
  late ScriptedLocationService gps;
  late FakeRoutingService routing;
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    gps = ScriptedLocationService();
    routing = FakeRoutingService();
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        // Flux communautaire coupé : sinon son Timer.periodic reste pendant
        // en fin de test. Il a son propre test dédié (mmo_feed_integration).
        communityFeedEnabledProvider.overrideWith((ref) => false),
        // Une carte MapLibre crée une vue de plateforme, inexistante dans
        // flutter_test. On la retire : ces tests vérifient tout ce qui
        // l'entoure, pas le rendu de la carte lui-même.
        mapSurfaceEnabledProvider.overrideWithValue(false),
        permissionFlowProvider.overrideWithValue(GrantedPermissionFlow()),
        locationServiceProvider.overrideWithValue(gps),
        routingServiceProvider.overrideWithValue(routing),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<void> pumpMap(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(body: MapScreen()),
        ),
      ),
    );
    await tester.pump();
  }

  /// Fournit une position : sans elle, l'écran affiche l'explication de
  /// permission et aucune carte n'existe.
  Future<void> giveFix(WidgetTester tester, {double speed = 0}) async {
    await container.read(trackingProvider.notifier).enableLocation();
    gps.push(
      GeoSample(
        lat: 48.8584,
        lon: 2.2945,
        accuracyM: 8,
        recordedAt: DateTime.utc(2026, 1, 1),
        speedMps: speed,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> giveRoute(WidgetTester tester) async {
    await container
        .read(navProvider.notifier)
        .goTo(const RoutePoint(48.87, 2.30), label: 'Gare du Nord');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('sans position, l écran propose d activer la localisation',
      (tester) async {
    await pumpMap(tester);
    expect(find.text('Activer'), findsOneWidget);
  });

  testWidgets('à l accueil : barre de recherche, pas de Démarrer',
      (tester) async {
    await pumpMap(tester);
    await giveFix(tester);

    // La barre de recherche d'accueil (avec sa loupe).
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.text('Où allez-vous ?'), findsOneWidget);
    // « Démarrer » n'a pas de sens sans destination : on ne l'affiche pas.
    expect(find.text('Démarrer'), findsNothing);
    // Les options d'itinéraire, elles, restent accessibles.
    expect(find.byIcon(Icons.tune), findsOneWidget);
  });

  group('régression : options d itinéraire toujours atteignables', () {
    testWidgets('le bouton d options est présent HORS trajet (accueil)',
        (tester) async {
      await pumpMap(tester);
      await giveFix(tester); // position seule, aucun itinéraire

      // Régler péage/autoroute doit être possible avant même de choisir une
      // destination — pas seulement en cours de route.
      expect(find.byIcon(Icons.tune), findsOneWidget);
    });

    testWidgets('le bouton d options est présent avec un itinéraire',
        (tester) async {
      await pumpMap(tester);
      await giveFix(tester);
      await giveRoute(tester);

      expect(find.byIcon(Icons.tune), findsOneWidget,
          reason: 'sans lui, impossible d éviter péages et autoroutes');
    });

    testWidgets('il survit au démarrage du trajet', (tester) async {
      await pumpMap(tester);
      await giveFix(tester);
      await giveRoute(tester);
      await container.read(trackingProvider.notifier).startTrip();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // La régression : la carte de manœuvre remplaçait le panneau, et le
      // bouton d options disparaissait exactement quand on roulait.
      expect(find.byIcon(Icons.tune), findsOneWidget);
      // « Effacer l itinéraire » et « Arrêter » ont fusionné en un seul
      // « Terminer » (icône stop) : arrêter un trajet, c'est le finir.
      expect(find.text('Arrêter'), findsOneWidget,
          reason: 'terminer le trajet doit rester possible');
    });

    testWidgets('la feuille d options ouvre et liste les filtres',
        (tester) async {
      await pumpMap(tester);
      await giveFix(tester);
      await giveRoute(tester);

      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();

      expect(find.text('Éviter les péages'), findsOneWidget);
      expect(find.text('Éviter les autoroutes'), findsOneWidget);
      expect(find.text('Éviter les ferries'), findsOneWidget);
      expect(find.text('Le plus court'), findsOneWidget);
      expect(find.text('Voiture'), findsOneWidget);
      expect(find.text('Vélo'), findsOneWidget);
    });

    testWidgets('cocher une option relance le calcul', (tester) async {
      await pumpMap(tester);
      await giveFix(tester);
      await giveRoute(tester);
      expect(routing.calls, 1);

      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Éviter les péages'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(routing.calls, 2);
      expect(routing.lastOptions?.avoidTolls, isTrue);
    });
  });

  group('régression : « Arrêter » termine tout (trajet + itinéraire)', () {
    testWidgets('après Arrêter, plus aucun panneau ni itinéraire',
        (tester) async {
      await pumpMap(tester);
      await giveFix(tester, speed: 10);
      await giveRoute(tester);
      await container.read(trackingProvider.notifier).startTrip();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // En trajet : le bouton rouge dit « Arrêter ».
      expect(find.text('Arrêter'), findsOneWidget);

      await tester.tap(find.text('Arrêter'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Un seul geste doit avoir TOUT terminé : plus d itinéraire, plus de
      // panneau en haut, enregistrement clos. C est le bug corrigé — l ancien
      // panneau « Terminer » n effaçait que l itinéraire et restait affiché.
      expect(container.read(navProvider), isA<NavIdle>(),
          reason: 'l itinéraire est effacé');
      expect(container.read(trackingProvider).isRecording, isFalse,
          reason: 'l enregistrement est clos');
      expect(find.text('Gare du Nord'), findsNothing,
          reason: 'plus de panneau d itinéraire en haut');
      expect(find.text('Où allez-vous ?'), findsOneWidget,
          reason: 'retour à l accueil : la barre de recherche');
    });
  });

  group('régression : guidage lié au trajet, pas à l itinéraire', () {
    testWidgets('un itinéraire seul n affiche pas de manœuvre', (tester) async {
      await pumpMap(tester);
      await giveFix(tester);
      await giveRoute(tester);

      // Panneau oui, guidage pas-à-pas non : on n a pas démarré de trajet.
      expect(find.text('Gare du Nord'), findsOneWidget);
      expect(find.textContaining('Restant'), findsNothing);
    });

    testWidgets('arrêter le trajet fait disparaître les cartes de manœuvre',
        (tester) async {
      await pumpMap(tester);
      await giveFix(tester, speed: 10);
      await giveRoute(tester);

      final ctrl = container.read(trackingProvider.notifier);
      await ctrl.startTrip();
      // Une position en route : elle alimente l avancement.
      gps.push(
        GeoSample(
          lat: 48.8590,
          lon: 2.2950,
          accuracyM: 8,
          recordedAt: DateTime.utc(2026, 1, 1, 0, 0, 5),
          speedMps: 10,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Restant'), findsOneWidget);

      await ctrl.stopTrip();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // La régression : les cartes « tournez à gauche » restaient à l écran
      // après l arrêt, tant qu un itinéraire traînait.
      expect(find.text('Restant'), findsNothing);
      expect(find.text('Parcouru'), findsNothing);
    });
  });

  group('régression : la vue navigation s active sans nouveau fix', () {
    testWidgets('démarrer un trajet arme la caméra immédiatement',
        (tester) async {
      await pumpMap(tester);
      await giveFix(tester);

      // Aucun fix supplémentaire n est fourni : avec distanceFilter 10 m,
      // un utilisateur immobile n en produit aucun. La vue navigation
      // devait quand même s activer.
      await container.read(trackingProvider.notifier).startTrip();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final screen = tester.state(find.byType(MapScreen));
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugNavMode, isTrue,
          reason: 'la caméra de navigation doit être armée');
    });

    testWidgets('arrêter le trajet quitte la vue navigation', (tester) async {
      await pumpMap(tester);
      await giveFix(tester);

      final ctrl = container.read(trackingProvider.notifier);
      await ctrl.startTrip();
      await tester.pump();
      await ctrl.stopTrip();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final screen = tester.state(find.byType(MapScreen));
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugNavMode, isFalse);
    });
  });

  group('régression : chercher une destination ne gèle pas la caméra', () {
    /// Ce chemin coupait le suivi SANS armer la reprise, contrairement à
    /// l appui long sur la carte qui, lui, appelait `_stopFollowing`.
    /// Conséquence : en roulant, la caméra restait au point du choix pendant
    /// que le véhicule continuait, et les bandeaux « Position estimée » puis
    /// « Signal perdu » finissaient par s afficher alors que le GPS marchait.
    testWidgets('le suivi reprend tout seul après un choix de destination',
        (tester) async {
      container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
        // Flux communautaire coupé : sinon son Timer.periodic reste pendant
        // en fin de test. Il a son propre test dédié (mmo_feed_integration).
        communityFeedEnabledProvider.overrideWith((ref) => false),
          mapSurfaceEnabledProvider.overrideWithValue(false),
          permissionFlowProvider.overrideWithValue(GrantedPermissionFlow()),
          locationServiceProvider.overrideWithValue(gps),
          routingServiceProvider.overrideWithValue(routing),
          // Sans ce double, l écran de recherche interrogerait le vrai
          // serveur Photon depuis un test.
          geocodingServiceProvider.overrideWithValue(
            FakeGeocodingService(results: const [
              Place(point: RoutePoint(48.87, 2.30), name: 'Gare du Nord'),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);

      await pumpMap(tester);
      await giveFix(tester, speed: 12);
      await container.read(trackingProvider.notifier).startTrip();
      await tester.pump(const Duration(milliseconds: 100));

      final screen = tester.state(find.byType(MapScreen));
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugFollow, isTrue,
          reason: 'le suivi est actif au départ');

      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Gare');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Gare du Nord').last);
      await tester.pumpAndSettle();

      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugFollow, isFalse,
          reason: 'le temps de voir l itinéraire, le suivi se relâche');

      // Le délai de reprise vaut 8 s.
      await tester.pump(const Duration(seconds: 9));
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugFollow, isTrue,
          reason: 'laisser la caméra perdue après un geste est un défaut, '
              'pas une préférence');
    });
  });

  group('régression : déplacer la carte en navigation ne la recentre pas', () {
    // Le tick de navigation poussait la caméra à 60 Hz sans regarder le
    // suivi : dès qu'on déplaçait la carte pour voir devant, elle revenait
    // aussitôt sur le véhicule. On le prouve en comptant les recentrages.
    testWidgets('la caméra cesse de suivre au déplacement, reprend au bouton',
        (tester) async {
      await pumpMap(tester);
      await giveFix(tester, speed: 12);
      await container.read(trackingProvider.notifier).startTrip();
      await tester.pump(const Duration(milliseconds: 100));

      final screen = tester.state(find.byType(MapScreen));
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugNavMode, isTrue);
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugFollow, isTrue);

      // Sans surface, le suivi de position ne vise jamais : on arme le tick
      // avec un fix, comme le ferait `_aimCamera` en conditions réelles.
      // ignore: avoid_dynamic_calls
      (screen as dynamic).debugArmTicker();
      // Un tick établit la base de temps (dt=0), les suivants avancent. En
      // test, chaque pump = une frame ; il en faut donc plusieurs.
      Future<void> frames(int n) async {
        for (var i = 0; i < n; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      // En suivi, le tick recentre la caméra.
      // ignore: avoid_dynamic_calls
      (screen as dynamic).debugCameraPushes = 0;
      await frames(6);
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugCameraPushes, greaterThan(0),
          reason: 'en suivi, la caméra colle au véhicule');

      // Déplacer la carte relâche le suivi.
      // ignore: avoid_dynamic_calls
      (screen as dynamic).debugPanAway();
      await tester.pump();
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugFollow, isFalse);

      // Le tick ne recentre plus : on peut regarder devant. (Le marqueur, lui,
      // continue de bouger — il n'est pas compté ici.)
      // ignore: avoid_dynamic_calls
      (screen as dynamic).debugCameraPushes = 0;
      await frames(6);
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugCameraPushes, 0,
          reason: 'carte déplacée : la caméra ne saute pas sur le véhicule');

      // Le bouton de recentrage rétablit le suivi (avant les 8 s de reprise
      // automatique).
      await tester.tap(find.byIcon(Icons.my_location));
      await tester.pump();
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugFollow, isTrue);
      // ignore: avoid_dynamic_calls
      (screen as dynamic).debugCameraPushes = 0;
      await frames(6);
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugCameraPushes, greaterThan(0),
          reason: 'recentré : la caméra suit de nouveau');
    });

    testWidgets('à l arrêt, la caméra n est plus repoussée en boucle',
        (tester) async {
      await pumpMap(tester);
      await giveFix(tester, speed: 0);
      await container.read(trackingProvider.notifier).startTrip();
      await tester.pump(const Duration(milliseconds: 100));

      final screen = tester.state(find.byType(MapScreen));
      // ignore: avoid_dynamic_calls
      (screen as dynamic).debugArmTicker(speed: 0.0);
      // ignore: avoid_dynamic_calls
      (screen as dynamic).debugCameraPushes = 0;
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      // Immobile : au plus une poussée (la première), puis plus rien — au lieu
      // de 60 par seconde vers le canal de plateforme.
      // ignore: avoid_dynamic_calls
      expect((screen as dynamic).debugCameraPushes, lessThanOrEqualTo(1));
    });
  });
}
