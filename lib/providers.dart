import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'core/config.dart';
import 'core/route.dart';
import 'core/sound_mode.dart';
import 'core/sun_times.dart';
import 'data/database.dart';
import 'features/map/map_controller.dart';
import 'features/nav/voice_service.dart';
import 'features/nav/mmo_feed_controller.dart';
import 'features/nav/speed_limit_controller.dart';
import 'data/favourite_repository.dart';
import 'data/marker_repository.dart';
import 'data/trip_repository.dart';
import 'location/location_service.dart';
import 'routing/geocoding_service.dart';
import 'routing/routing_service.dart';
import 'routing/osrm_routing_service.dart';
import 'routing/tomtom_routing_service.dart';
import 'routing/fallback_routing_service.dart';
import 'routing/speed_limit_service.dart';
import 'routing/mmo_service.dart';
import 'location/permission_flow.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final tripRepositoryProvider = Provider<TripRepository>(
  (ref) => TripRepository(ref.watch(databaseProvider)),
);

final permissionFlowProvider = Provider<PermissionFlow>(
  (ref) => const PermissionFlow(),
);

/// Bascule « mode démo » : rejoue une trace au lieu d'utiliser le GPS.
/// Change la source à chaud — le hot reload garde l'écran en place.
///
/// Armable au lancement : `flutter run --dart-define=DEMO=true`. Utile pour
/// dérouler un trajet sans bouger, et sur Linux desktop où geolocator n'a pas
/// d'implémentation. Windows, lui, est bien supporté (geolocator_windows).
const kDemoAtLaunch = bool.fromEnvironment('DEMO');

final demoModeProvider = StateProvider<bool>((ref) => kDemoAtLaunch);

/// Le véhicule fictif du mode démo.
///
/// Vit en dehors de [locationServiceProvider] pour que le contrôleur de
/// navigation puisse lui donner l'itinéraire sans que la source de positions
/// ait à lire l'état de navigation — ce qui ferait un cycle, la navigation
/// dépendant elle-même des positions.
final routeSimulatorProvider = Provider<RouteSimulatorLocationService>(
  (ref) => RouteSimulatorLocationService(
    // Lu paresseusement (`ref.read` au fil de l'eau, pas `watch` à la
    // construction) : sinon la source de positions dépendrait de la
    // limitation, qui dépend des positions — un cycle.
    currentLimitKmh: () => ref.read(speedLimitProvider)?.kmh.toDouble(),
  ),
);

final locationServiceProvider = Provider<LocationService>((ref) {
  return ref.watch(demoModeProvider)
      ? ref.watch(routeSimulatorProvider)
      : const GeolocatorLocationService();
});

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// Source d'itinéraires.
///
/// Le mode démo utilise le **vrai** moteur, comme le reste de l'app. Il ne
/// simule que la position : une ligne droite factice ne porte ni manœuvres,
/// ni durées, ni virages, donc ni guidage vocal, ni freinage, ni sortie
/// d'itinéraire. Ce qu'on veut éprouver sans bouger de sa chaise, c'est
/// précisément tout cela.
/// Avec une clé TomTom : TomTom en principal (seul à porter le trafic en temps
/// réel), puis Valhalla, puis OSRM en replis successifs si TomTom est
/// injoignable. Sans clé : l'ancienne chaîne Valhalla → OSRM.
///
/// Le repli ne se déclenche que sur une indisponibilité (voir
/// [FallbackRoutingService]) : un « aucun itinéraire » de TomTom reste final.
/// Trafic temps réel (TomTom) activé. **Coupé = aucun appel TomTom** : on
/// économise le quota (free tier ~2500 requêtes/jour PARTAGÉES par la clé).
/// Le routage retombe alors sur Valhalla/OSRM, gratuits mais sans trafic.
final trafficEnabledProvider = StateProvider<bool>((ref) => true);

final routingServiceProvider = Provider<RoutingService>(
  (ref) {
    final client = ref.watch(httpClientProvider);
    final offline = FallbackRoutingService(
      ValhallaRoutingService(client),
      OsrmRoutingService(client),
    );
    // TomTom (payant au-delà du quota) seulement si une clé existe ET que le
    // trafic est activé : sinon on ne consomme aucune requête TomTom.
    if (!hasTomTomKey || !ref.watch(trafficEnabledProvider)) return offline;
    return FallbackRoutingService(
      TomTomRoutingService(client),
      offline,
    );
  },
);

/// Limitation de vitesse de la route empruntée.
///
/// Donnée indicative venue d'OpenStreetMap : couverture mesurée à 84 % des
/// tronçons sur Paris-Versailles, dont 6 sur 6 en autoroute, mais nulle sur
/// certaines voies de desserte. Un panneau physique prime toujours.
final speedLimitServiceProvider = Provider<SpeedLimitService>(
  (ref) => ValhallaSpeedLimitService(ref.watch(httpClientProvider)),
);

/// Affichage de la limitation. Activable : la donnée est incomplète, et
/// certains préfèrent ne rien voir plutôt qu'une information par endroits.
final speedLimitEnabledProvider = StateProvider<bool>((ref) => true);

/// Préférences de calcul, modifiables depuis la feuille d'options.
final routeOptionsProvider =
    StateProvider<RouteOptions>((ref) => const RouteOptions());

/// Position courante exprimée comme point d'itinéraire.
///
/// Passe par le point de câblage plutôt que de faire dépendre `features/nav`
/// de `features/map` : une feature ne doit pas en importer une autre.
final currentRoutePointProvider = Provider<RoutePoint?>((ref) {
  final last = ref.watch(trackingProvider).last;
  return last == null ? null : RoutePoint(last.lat, last.lon);
});

/// Recherche de lieux.
///
/// Réelle en mode démo aussi : le faux service ne connaissait aucun lieu, si
/// bien qu'une recherche y répondait toujours « aucun résultat » et qu'aucun
/// trajet ne pouvait démarrer. Les doubles restent pour les tests, qui les
/// injectent explicitement.
final geocodingServiceProvider = Provider<GeocodingService>(
  (ref) => PhotonGeocodingService(ref.watch(httpClientProvider)),
);

/// Précision du dernier fix, en mètres. Utilisée pour élargir le seuil de
/// sortie d'itinéraire : un fix flou ne doit pas passer pour un écart.
final trackingLastAccuracyProvider = Provider<double?>(
  (ref) => ref.watch(trackingProvider).last?.accuracyM,
);

/// Vitesse instantanée, en m/s (0 à défaut). Exposée par le hub pour que
/// `features/nav` n'ait pas à importer `features/map` juste pour la lire :
/// sert notamment à anticiper l'affichage des voies plus tôt à haute vitesse.
final trackingSpeedProvider = Provider<double>(
  (ref) => ref.watch(trackingProvider).last?.speedMps ?? 0,
);

/// Mode sonore : voix complète, bip d'approche des repères seul, ou muet.
/// Un seul bouton le fait défiler.
final soundModeProvider = StateProvider<SoundMode>((ref) => SoundMode.voice);

/// Guidage vocal actif ? Vrai seulement en mode voix. Dérivé de
/// [soundModeProvider] pour que tous les points qui parlaient continuent de
/// ne parler qu'au bon moment, sans changement.
final voiceEnabledProvider =
    Provider<bool>((ref) => ref.watch(soundModeProvider).speaks);

/// Voix imposée par l'utilisateur, par son nom système. `null` = automatique.
///
/// Gardée par nom plutôt que par objet : c'est l'identifiant que le moteur
/// accepte, et il survit à un redémarrage là où un objet ne survivrait pas.
final preferredVoiceProvider = StateProvider<String?>((ref) => null);

/// Force le thème sombre quand on navigue de nuit.
///
/// Un téléphone resté en thème clair éblouit dans l'habitacle et détruit
/// l'adaptation nocturne de l'œil. Suivre le réglage du système ne suffit
/// pas : beaucoup de gens laissent leur téléphone en clair en permanence.
///
/// Cadré sur le **vrai crépuscule** à la position courante (calcul local, sans
/// réseau) : il fait jour à 21 h en juin, nuit à 17 h en décembre — une plage
/// fixe se tromperait la moitié de l'année. Faute de position (pas encore de
/// fix), on retombe sur une plage large 20 h–7 h.
final navDarkProvider = Provider<bool>((ref) {
  // Nuit = nuit, qu'on enregistre un trajet ou non : le thème sombre doit
  // s'appliquer à TOUTE l'app dès qu'il fait nuit, pas seulement en trajet.
  final here = ref.watch(trackingProvider).last;
  if (here != null) {
    return isNight(DateTime.now().toUtc(), here.lat, here.lon);
  }
  // Sans position (pas encore de fix), repli sur une plage large.
  final hour = DateTime.now().hour;
  return hour >= 20 || hour < 7;
});

final voiceServiceProvider = Provider<VoiceService>((ref) {
  final service = SystemVoiceService();
  ref.onDispose(service.stop);
  return service;
});

final markerRepositoryProvider = Provider<MarkerRepository>((ref) {
  final repo = MarkerRepository(ref.watch(databaseProvider));
  // Au démarrage, et là seulement : purger pendant un trajet ferait
  // disparaître un repère sous les yeux du conducteur.
  //
  // Jamais bloquant, jamais fatal : une base lente ou en cours de migration
  // ne doit pas empêcher l'app de fonctionner. Ne pas purger laisse au pire
  // quelques repères périmés — un écran blanc, lui, ne laisse rien.
  unawaited(
    repo
        .pruneStale()
        .timeout(const Duration(seconds: 10))
        .catchError((Object e) {
      developer.log('purge des repères impossible : $e', name: 'gps');
      return 0;
    }),
  );
  return repo;
});

final markersProvider = StreamProvider<List<Marker>>(
  (ref) => ref.watch(markerRepositoryProvider).watchAll(),
);

final favouriteRepositoryProvider = Provider<FavouriteRepository>(
  (ref) => FavouriteRepository(ref.watch(databaseProvider)),
);

/// Favoris (Domicile, Travail), en flux : la recherche les affiche en accès
/// rapide et se met à jour dès qu'on en définit un.
final favouritesProvider = StreamProvider<List<Favourite>>(
  (ref) => ref.watch(favouriteRepositoryProvider).watchAll(),
);

/// Alerte de proximité des repères, activable.
final markerAlertsEnabledProvider = StateProvider<bool>((ref) => true);

/// Flux Waze : recopie les signalements communautaires (police, accident,
/// danger, animaux, travaux) dans les repères. Éteint par défaut — c'est une
/// source externe, l'utilisateur l'active en connaissance de cause.
final communityFeedEnabledProvider = StateProvider<bool>((ref) => true);

/// Relais optionnel pour contourner le CORS en Flutter web. Vide = appel direct
/// à Waze (fonctionne sur mobile et desktop, échoue en navigateur).
/// Renseigne l'URL d'une fonction serverless qui recopie la réponse avec
/// l'en-tête `Access-Control-Allow-Origin: *`.
final communityRelayProvider = StateProvider<String?>((ref) => null);

/// Zone Waze : 'row' Europe/monde, 'na' Amérique du Nord, 'il' Israël.
final communityEnvProvider = StateProvider<String>((ref) => 'row');

final communityFeedServiceProvider = Provider<CommunityFeedService>(
  (ref) => CommunityFeedService(
    ref.watch(httpClientProvider),
    relayBase: ref.watch(communityRelayProvider),
  ),
);

final communityFeedProvider = Provider<CommunityFeed>((ref) {
  final feed = CommunityFeed(
    service: ref.watch(communityFeedServiceProvider),
    markers: ref.watch(markerRepositoryProvider),
    // Lu à chaque tick, jamais « watché » : le flux ne doit pas se reconstruire
    // à chaque pas de GPS, seulement lire la dernière position au moment voulu.
    position: () => ref.read(trackingProvider).last,
    env: ref.watch(communityEnvProvider),
  );
  ref.onDispose(feed.dispose);
  return feed;
});

/// Démarre ou arrête le flux selon l'interrupteur. À `watch` une fois depuis un
/// écran vivant (la carte) pour que la bascule prenne effet.
final communityFeedRunnerProvider = Provider<bool>((ref) {
  final on = ref.watch(communityFeedEnabledProvider);
  final feed = ref.watch(communityFeedProvider);
  if (on) {
    feed.start();
  } else {
    feed.stop();
  }
  return on;
});

/// Interrupteur de la surface de carte.
///
/// Une carte MapLibre crée une vue de plateforme, qui n'existe pas dans
/// `flutter_test` : la construire y ferait échouer tout test d'écran. Les
/// tests le passent à `false` et vérifient tout ce qui entoure la carte.
final mapSurfaceEnabledProvider = Provider<bool>((ref) => true);

/// Totaux de l'historique : nombre de trajets, distance et durée cumulées.
final tripTotalsProvider =
    StreamProvider<({int count, double distanceM, Duration duration})>(
  (ref) => ref.watch(tripRepositoryProvider).watchTotals(),
);
