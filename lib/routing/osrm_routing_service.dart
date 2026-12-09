import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:google_polyline_algorithm/google_polyline_algorithm.dart';
import 'package:http/http.dart' as http;

import '../core/map_tiles.dart';
import '../core/route.dart';
import 'routing_service.dart';

/// Client du serveur public de démonstration OSRM.
///
/// Sert de **repli** quand Valhalla est injoignable. OSRM n'est pas aussi
/// riche — pas d'options péage/autoroute/ferry, pas de guidage déjà localisé —
/// mais il renvoie une géométrie, une distance et une durée, ce qui suffit à
/// garder la navigation vivante le temps que Valhalla revienne.
///
/// ATTENTION — le serveur public `router.project-osrm.org` est réservé au
/// développement et à la démo, sans garantie de disponibilité. Pour publier,
/// auto-héberger OSRM et changer [baseUrl].
class OsrmRoutingService implements RoutingService {
  OsrmRoutingService(
    this._client, {
    this.baseUrl = 'https://router.project-osrm.org',
    this.timeout = const Duration(seconds: 12),
  });

  final http.Client _client;
  final String baseUrl;
  final Duration timeout;

  @override
  Future<List<NavRoute>> routes({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async {
    // OSRM attend les coordonnées en lon,lat (l'inverse de l'usage courant).
    final coords = [
      from,
      ...via,
      to,
    ].map((p) => '${p.lon},${p.lat}').join(';');

    final uri = Uri.parse('$baseUrl/route/v1/driving/$coords').replace(
      queryParameters: const {
        'overview': 'full',
        'geometries': 'polyline6',
        'steps': 'true',
        'alternatives': 'true',
      },
    );

    http.Response response;
    try {
      response = await _client.get(
        uri,
        // Les serveurs communautaires OSM refusent le trafic non identifié.
        headers: const {'User-Agent': kHttpUserAgent},
      ).timeout(timeout);
    } on TimeoutException {
      throw const RoutingFailure(RoutingFailureKind.timeout);
    } on SocketException catch (e) {
      // Résolution DNS ou connexion impossible : le réseau lui-même manque.
      throw RoutingFailure(RoutingFailureKind.offline, '$e');
    } catch (e) {
      // Tout le reste vient plus probablement du service que du réseau.
      throw RoutingFailure(RoutingFailureKind.serviceUnreachable, '$e');
    }

    if (response.statusCode == 429) {
      throw const RoutingFailure(RoutingFailureKind.rateLimited);
    }
    // OSRM répond 400 avec `code: NoRoute` / `NoSegment` quand aucun chemin
    // n'existe ; `parseOsrm` le traduit en noRoute via le champ `code`.
    if (response.statusCode != 200 && response.statusCode != 400) {
      throw RoutingFailure(
        RoutingFailureKind.serverError,
        'HTTP ${response.statusCode}',
      );
    }

    return parseOsrm(utf8.decode(response.bodyBytes));
  }

  @override
  Future<NavRoute> route({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async =>
      (await routes(from: from, to: to, via: via, options: options)).first;

  /// Décode une réponse OSRM en [NavRoute], principal en tête.
  ///
  /// Séparé de l'envoi pour être testable sans réseau.
  static List<NavRoute> parseOsrm(String body) {
    final root = jsonDecode(body) as Map<String, dynamic>;

    // OSRM signale l'absence de chemin par un `code` autre que « Ok ».
    final code = root['code'] as String?;
    if (code != null && code != 'Ok') {
      throw const RoutingFailure(RoutingFailureKind.noRoute);
    }

    final routes = (root['routes'] as List?) ?? const [];
    if (routes.isEmpty) {
      throw const RoutingFailure(RoutingFailureKind.noRoute);
    }

    final out = <NavRoute>[];
    for (final r in routes) {
      if (r is! Map<String, dynamic>) continue;
      try {
        out.add(_parseRoute(r));
      } on RoutingFailure {
        // Une alternative illisible ne doit pas faire perdre le principal.
        continue;
      }
    }
    if (out.isEmpty) {
      throw const RoutingFailure(RoutingFailureKind.noRoute);
    }
    return out;
  }

  static NavRoute _parseRoute(Map<String, dynamic> route) {
    final geometry = route['geometry'] as String?;
    final points = <RoutePoint>[
      if (geometry != null)
        ...decodePolyline(geometry, accuracyExponent: 6)
            .map((c) => RoutePoint(c[0].toDouble(), c[1].toDouble())),
    ];
    if (points.length < 2) {
      throw const RoutingFailure(RoutingFailureKind.noRoute);
    }

    final maneuvers = <Maneuver>[];
    for (final leg in (route['legs'] as List?) ?? const []) {
      if (leg is! Map<String, dynamic>) continue;
      for (final step in (leg['steps'] as List?) ?? const []) {
        if (step is! Map<String, dynamic>) continue;
        final name = (step['name'] as String?) ?? '';
        final man = (step['maneuver'] as Map<String, dynamic>?) ?? const {};
        maneuvers.add(
          Maneuver(
            instruction: _instruction(
              man['type'] as String?,
              man['modifier'] as String?,
              name,
            ),
            streetNames: name.isEmpty ? const [] : [name],
            distanceM: (step['distance'] as num?)?.toDouble() ?? 0,
            duration: Duration(
              seconds: ((step['duration'] as num?)?.toDouble() ?? 0).round(),
            ),
          ),
        );
      }
    }
    // Faute de manœuvres exploitables, une consigne minimale vaut mieux que
    // rien : la géométrie reste suivie, l'arrivée reste annoncée.
    if (maneuvers.isEmpty) {
      maneuvers.add(
        Maneuver(
          instruction: 'Rejoindre la destination',
          distanceM: (route['distance'] as num?)?.toDouble() ?? 0,
          duration: Duration(
            seconds: ((route['duration'] as num?)?.toDouble() ?? 0).round(),
          ),
        ),
      );
    }

    return NavRoute(
      points: points,
      maneuvers: maneuvers,
      distanceM: (route['distance'] as num?)?.toDouble() ?? 0,
      duration: Duration(
        seconds: ((route['duration'] as num?)?.toDouble() ?? 0).round(),
      ),
      // OSRM ne rapporte ni péage ni ferry.
      hasTolls: false,
      hasFerries: false,
    );
  }

  /// Phrase française courte déduite du type/modificateur OSRM et du nom de
  /// rue. Volontairement sommaire : OSRM ne localise rien, et le repli n'a pas
  /// à rivaliser avec le guidage riche de Valhalla.
  static String _instruction(String? type, String? modifier, String name) {
    final sur = name.isEmpty ? '' : ' sur $name';
    switch (type) {
      case 'depart':
        return name.isEmpty ? 'Prendre la route' : 'Partir$sur';
      case 'arrive':
        return 'Vous êtes arrivé';
      case 'turn':
      case 'end of road':
      case 'fork':
        return '${_turn(modifier)}$sur';
      case 'roundabout':
      case 'rotary':
        return 'Prendre le rond-point$sur';
      case 'merge':
        return 'S\'insérer$sur';
      case 'on ramp':
        return 'Prendre la bretelle d\'accès$sur';
      case 'off ramp':
        return 'Prendre la sortie$sur';
      case 'continue':
      case 'new name':
        return 'Continuer$sur';
      default:
        return name.isEmpty ? 'Continuer' : 'Continuer$sur';
    }
  }

  static String _turn(String? modifier) {
    switch (modifier) {
      case 'left':
        return 'Tourner à gauche';
      case 'right':
        return 'Tourner à droite';
      case 'slight left':
        return 'Serrer à gauche';
      case 'slight right':
        return 'Serrer à droite';
      case 'sharp left':
        return 'Tourner franchement à gauche';
      case 'sharp right':
        return 'Tourner franchement à droite';
      case 'uturn':
        return 'Faire demi-tour';
      case 'straight':
        return 'Continuer tout droit';
      default:
        return 'Tourner';
    }
  }
}
