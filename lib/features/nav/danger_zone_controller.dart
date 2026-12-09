import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/danger_zone_alert.dart';
import '../../core/route.dart' show RoutePoint, distanceBetween, NavRoute;
import '../../routing/osm_radar_service.dart';
import '../map/map_controller.dart';
import '../../core/speed_camera.dart';
import '../../providers.dart';
import 'nav_controller.dart';

/// Radars chargés depuis l'asset, une fois.
///
/// Fichier vide par défaut : aucune position n'est fournie tant qu'on n'y
/// dépose pas le jeu officiel data.gouv.fr. La liste vide ne déclenche donc
/// aucune alerte — le comportement voulu tant qu'il n'y a pas de donnée sûre.
final speedCamerasProvider = FutureProvider<List<SpeedCamera>>((ref) async {
  try {
    final csv = await rootBundle.loadString('assets/radars.csv');
    return parseRadarsCsv(csv);
  } catch (_) {
    return const [];
  }
});

/// Radars du monde entier (OpenStreetMap), activable. Coupe le réseau si off.
final worldRadarsEnabledProvider = StateProvider<bool>((ref) => true);

final osmRadarServiceProvider = Provider<OsmRadarService>(
  (ref) => OsmRadarService(ref.watch(httpClientProvider)),
);

/// Radars OSM autour de la position, rafraîchis quand on s'est assez déplacé.
/// Séparé du fichier France : l'un est hors-ligne et officiel, l'autre couvre
/// le reste du monde en direct.
final osmRadarsProvider =
    NotifierProvider<OsmRadarController, List<SpeedCamera>>(
  OsmRadarController.new,
);

class OsmRadarController extends Notifier<List<SpeedCamera>> {
  RoutePoint? _dernierFetch;
  bool _enCours = false;

  @override
  List<SpeedCamera> build() {
    ref.listen(trackingProvider, (_, next) {
      final p = next.last;
      if (p == null) return;
      if (!ref.read(worldRadarsEnabledProvider)) return;
      // Re-télécharge seulement si on a bougé de plus de 5 km depuis le dernier
      // fetch : inutile de marteler Overpass en restant sur place.
      final ici = RoutePoint(p.lat, p.lon);
      if (_dernierFetch != null && distanceBetween(_dernierFetch!, ici) < 5000) {
        return;
      }
      _dernierFetch = ici;
      unawaited(_charger(p.lat, p.lon));
    });
    return const [];
  }

  Future<void> _charger(double lat, double lon) async {
    if (_enCours) return;
    _enCours = true;
    try {
      state = await ref.read(osmRadarServiceProvider).around(lat: lat, lon: lon);
    } catch (_) {
      // Réseau coupé ou tous les miroirs down : on garde ce qu'on avait, on
      // réessaiera au prochain déplacement. Jamais bloquant.
    } finally {
      _enCours = false;
    }
  }
}

/// TOUS les radars du trajet en cours : couloir OSM le long de la polyline,
/// rechargé à chaque changement d'itinéraire. Couvre l'intégralité du trajet
/// A→B, au-delà de la fenêtre autour de la position.
final routeRadarsProvider =
    NotifierProvider<RouteRadarController, List<SpeedCamera>>(
  RouteRadarController.new,
);

class RouteRadarController extends Notifier<List<SpeedCamera>> {
  NavRoute? _charge;
  bool _enCours = false;

  @override
  List<SpeedCamera> build() {
    ref.listen(navProvider, (_, next) {
      if (next is NavRouteReady) {
        if (!ref.read(worldRadarsEnabledProvider)) return;
        // Même itinéraire (simple mise à jour d'avancement) : rien à refaire.
        if (identical(next.route, _charge)) return;
        _charge = next.route;
        // Tous les trajets proposés (actif + alternatives) : on veut les radars
        // de chacun, pas seulement de l'actif.
        final routes = <List<RoutePoint>>[
          next.route.points,
          for (final a in next.alternatives) a.points,
        ];
        unawaited(_charger(routes));
      } else {
        _charge = null;
        state = const [];
      }
    });

    // Un itinéraire peut déjà être prêt au premier accès à ce provider : le
    // listener ne se déclenche pas rétroactivement, donc on lance le fetch ici.
    final cur = ref.read(navProvider);
    if (cur is NavRouteReady && ref.read(worldRadarsEnabledProvider)) {
      _charge = cur.route;
      unawaited(_charger([
        cur.route.points,
        for (final a in cur.alternatives) a.points,
      ]));
    }
    return const [];
  }

  Future<void> _charger(List<List<RoutePoint>> routes) async {
    if (_enCours) return;
    _enCours = true;
    try {
      state = await ref.read(osmRadarServiceProvider).alongRoutes(routes);
    } catch (_) {
      // Overpass injoignable : on garde ce qu'on a ; le fetch autour de la
      // position prend le relais.
    } finally {
      _enCours = false;
    }
  }
}

/// Radars OSM de la ZONE REGARDÉE (centre de la carte), pour les voir partout
/// dans le monde, pas seulement autour de la position ou sur le trajet. Piloté
/// par la caméra : rechargé quand on déplace/zoom la carte, avec un seuil de
/// distance pour ne pas marteler Overpass.
final browseRadarsProvider =
    NotifierProvider<BrowseRadarController, List<SpeedCamera>>(
  BrowseRadarController.new,
);

class BrowseRadarController extends Notifier<List<SpeedCamera>> {
  RoutePoint? _dernier;
  bool _enCours = false;

  @override
  List<SpeedCamera> build() => const [];

  /// Demande les radars autour du centre de la carte. Ignoré si trop dézoomé
  /// (la zone serait immense) ou si on n'a pas assez bougé depuis le dernier
  /// chargement.
  void requestAround(double lat, double lon, double zoom) {
    if (!ref.read(worldRadarsEnabledProvider)) return;
    if (zoom < 8.5) {
      // Trop large : une requête couvrirait un pays entier. On efface pour ne
      // pas laisser des radars d'une zone qu'on ne regarde plus.
      _dernier = null;
      if (state.isNotEmpty) state = const [];
      return;
    }
    final ici = RoutePoint(lat, lon);
    if (_dernier != null && distanceBetween(_dernier!, ici) < 12000) return;
    _dernier = ici;
    unawaited(_charger(lat, lon));
  }

  Future<void> _charger(double lat, double lon) async {
    if (_enCours) return;
    _enCours = true;
    try {
      state = await ref
          .read(osmRadarServiceProvider)
          .around(lat: lat, lon: lon, radiusM: 30000);
    } catch (_) {
      // Overpass injoignable : on garde ce qu'on a.
    } finally {
      _enCours = false;
    }
  }
}

/// TOUS les radars du monde (OpenStreetMap), embarqués dans l'app.
///
/// ~77 000 nœuds lus depuis un asset compact (`assets/world_radars.csv`), pas
/// depuis le réseau : Overpass rate-limite (429) et met des minutes à répondre
/// pour le monde entier. En asset, c'est immédiat, hors-ligne, et sans requête
/// qui vide la batterie. Le fichier est régénéré hors-ligne (script), pas à
/// l'exécution.
final worldRadarsProvider = FutureProvider<List<SpeedCamera>>((ref) async {
  if (!ref.read(worldRadarsEnabledProvider)) return const [];
  try {
    final csv = await rootBundle.loadString('assets/world_radars.csv');
    return parseWorldRadarsCsv(csv);
  } catch (_) {
    return const [];
  }
});

/// Tous les radars à dessiner et surveiller : France officielle + tous les
/// radars OSM du monde. On les EMPILE sans dédoublonner — 77 000 × 3 350
/// comparaisons seraient un gel, et c'est inutile : la couleur (orange France /
/// violet monde) distingue l'origine, un doublon superposé est invisible.
final allSpeedCamerasProvider = Provider<List<SpeedCamera>>((ref) {
  final france = ref.watch(speedCamerasProvider).valueOrNull ?? const [];
  final world = ref.watch(worldRadarsProvider).valueOrNull ?? const [];
  return [...france, ...world];
});

/// Alerte radars activable. Comme la limitation, certains préfèrent ne rien
/// voir.
final dangerZoneEnabledProvider = StateProvider<bool>((ref) => true);

/// Alerte de zone de danger en cours, à afficher.
final dangerZoneAlertProvider =
    NotifierProvider<DangerZoneController, DangerAlert?>(
  DangerZoneController.new,
);

/// Surveille l'approche des radars et déclenche l'alerte, selon le profil du
/// pays.
class DangerZoneController extends Notifier<DangerAlert?> {
  late final DangerZoneWatcher _watcher = DangerZoneWatcher(profile: _profile);

  Timer? _dismissTimer;

  /// Profil déduit du pays de l'appareil : zone de danger en France, position
  /// exacte ailleurs (approximation assumée, comme pour la limite par défaut).
  LegalProfile get _profile =>
      PlatformDispatcher.instance.locale.countryCode == 'FR'
          ? LegalProfile.franceDangerZone
          : LegalProfile.open;

  @override
  DangerAlert? build() {
    ref.listen(trackingProvider, (_, next) {
      final position = next.last;
      if (position == null) return;
      if (!ref.read(dangerZoneEnabledProvider)) return;

      final cameras = ref.read(allSpeedCamerasProvider);
      if (cameras.isEmpty) return;

      final alerts = _watcher.check(position, cameras);
      if (alerts.isEmpty) return;

      final alert = alerts.first;

      // On annonce l'entrée en zone (une fois), mais JAMAIS le dépassement de
      // vitesse : se faire dire « vous allez trop vite » est agaçant. Le
      // dépassement reste signalé visuellement (bandeau rouge, anneau du
      // compteur), sans un mot.
      if (alert.kind == DangerAlertKind.enterZone &&
          ref.read(voiceEnabledProvider)) {
        unawaited(ref.read(voiceServiceProvider).speak(alert.spoken));
      }

      state = alert;
      _dismissTimer?.cancel();
      _dismissTimer = Timer(const Duration(seconds: 8), () {
        if (state == alert) state = null;
      });
    });

    ref.onDispose(() => _dismissTimer?.cancel());
    return null;
  }

  void dismiss() => state = null;
}
