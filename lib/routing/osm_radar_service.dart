/// Récupération des radars OSM via Overpass. Seule couche réseau du monde-entier.
///
/// Overpass est public, gratuit, sans clé ni token — contrairement au flux Waze.
/// Plusieurs miroirs existent : si l'un tombe, on bascule sur le suivant. C'est
/// la réparation « en quelques secondes » : la liste de miroirs est ici, en
/// clair, et [OsmRadarService.mirrors] peut être surchargée sans toucher au
/// reste du code.
library;

import 'dart:convert';
import 'package:http/http.dart' as http;

import '../core/route.dart' show RoutePoint;
import '../core/speed_camera.dart';
import 'osm_radar_source.dart';

class OsmRadarService {
  OsmRadarService(this._client, {List<String>? mirrors})
      : mirrors = mirrors ?? kOverpassMirrors;

  final http.Client _client;

  /// Miroirs Overpass, essayés dans l'ordre. Modifier cette liste = réparer
  /// le service si un endpoint change ou tombe, sans rien recompiler d'autre.
  final List<String> mirrors;

  /// Radars OSM autour d'un point. Essaie chaque miroir jusqu'à une réponse
  /// exploitable ; lève seulement si TOUS échouent.
  Future<List<SpeedCamera>> around({
    required double lat,
    required double lon,
    int radiusM = 10000,
  }) =>
      _run(overpassQuery(lat: lat, lon: lon, radiusM: radiusM));

  /// TOUS les radars le long de l'itinéraire (couloir de `corridorM` autour de
  /// la polyline) — pas seulement autour de la position. Vide si moins de deux
  /// points.
  Future<List<SpeedCamera>> alongRoute(
    List<RoutePoint> route, {
    int corridorM = 300,
  }) {
    if (route.length < 2) return Future.value(const []);
    return _run(overpassQueryAlongRoute(route, corridorM: corridorM));
  }

  /// TOUS les radars du monde, en une requête (grosse, une fois).
  Future<List<SpeedCamera>> world() => _run(overpassQueryWorld());

  /// TOUS les radars le long de PLUSIEURS itinéraires (actif + alternatives),
  /// en une seule requête.
  Future<List<SpeedCamera>> alongRoutes(
    List<List<RoutePoint>> routes, {
    int corridorM = 300,
  }) {
    final utiles = routes.where((r) => r.length >= 2).toList();
    if (utiles.isEmpty) return Future.value(const []);
    return _run(overpassQueryAlongRoutes(utiles, corridorM: corridorM));
  }

  /// Envoie une requête Overpass, essaie chaque miroir jusqu'à une réponse
  /// exploitable ; lève seulement si TOUS échouent.
  Future<List<SpeedCamera>> _run(String query) async {
    Object? derniereErreur;
    for (final base in mirrors) {
      try {
        final res = await _client.post(
          Uri.parse(base),
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {'data': query},
        );
        if (res.statusCode != 200) {
          derniereErreur = 'HTTP ${res.statusCode}';
          continue;
        }
        final body = jsonDecode(res.body);
        if (body is! Map<String, dynamic>) continue;
        return radarsFromOverpass(body);
      } catch (e) {
        derniereErreur = e;
      }
    }
    throw OverpassException(derniereErreur);
  }
}

/// Miroirs officiels Overpass (au 2026-09). En clair exprès : si un jour l'un
/// disparaît, il suffit d'éditer cette liste pour réparer.
const List<String> kOverpassMirrors = [
  'https://overpass-api.de/api/interpreter',
  'https://overpass.kumi.systems/api/interpreter',
  'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
];

class OverpassException implements Exception {
  const OverpassException(this.cause);
  final Object? cause;
  @override
  String toString() => 'Overpass indisponible sur tous les miroirs ($cause).';
}
