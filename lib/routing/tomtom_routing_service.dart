import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:http/http.dart' as http;

import '../core/config.dart';
import '../core/map_tiles.dart';
import '../core/route.dart';
import 'routing_service.dart';

/// Client de l'API Routing de TomTom.
///
/// Son intérêt sur Valhalla/OSRM : le **trafic en temps réel**. La durée
/// renvoyée inclut les ralentissements du moment (`trafficDelayInSeconds`), et
/// les sections encombrées (`sectionType == 'TRAFFIC'`) permettent de colorer
/// le tracé. C'est pour cela qu'il passe en principal quand une clé est
/// disponible, Valhalla restant le repli (guidage français riche, péages).
///
/// La clé est une clé client, lue depuis [kTomTomKey] : à restreindre par
/// domaine dans le tableau de bord TomTom.
class TomTomRoutingService implements RoutingService {
  TomTomRoutingService(
    this._client, {
    this.baseUrl = 'https://api.tomtom.com/routing/1/calculateRoute',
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
    // TomTom attend les coordonnées en `lat,lon`, chaque point séparé par `:`,
    // les étapes intermédiaires intercalées dans l'ordre.
    final coords = [from, ...via, to]
        .map((p) => '${p.lat},${p.lon}')
        .join(':');

    // Certains paramètres se répètent (sectionType, avoid). Un `Uri` accepte
    // une liste de valeurs par clé, ce qui produit `?k=a&k=b`.
    final params = <String, dynamic>{
      'key': kTomTomKey,
      'traffic': 'true',
      'maxAlternatives': '2',
      // Deux types de sections demandés en même temps (clé répétée).
      'sectionType': ['traffic', 'tollRoad'],
      'instructionsType': 'text',
      'language': 'fr-FR',
      // Impose le calcul de toutes les variantes de temps (avec/sans trafic).
      'computeTravelTimeFor': 'all',
      if (options.preferShortest) 'routeType': 'shortest',
    };

    // Préférences d'évitement. `avoid` se répète lui aussi.
    final avoid = <String>[
      if (options.avoidTolls) 'tollRoads',
      if (options.avoidHighways) 'motorways',
      if (options.avoidFerries) 'ferries',
    ];
    if (avoid.isNotEmpty) params['avoid'] = avoid;

    final uri = Uri.parse('$baseUrl/$coords/json')
        .replace(queryParameters: params);

    http.Response response;
    try {
      response = await _client
          .get(uri, headers: const {'User-Agent': kHttpUserAgent})
          .timeout(timeout);
    } on TimeoutException {
      throw const RoutingFailure(RoutingFailureKind.timeout);
    } on SocketException catch (e) {
      // Résolution DNS ou connexion impossible : le réseau lui-même manque.
      throw RoutingFailure(RoutingFailureKind.offline, '$e');
    } catch (e) {
      // Tout le reste vient plus probablement du service que du réseau.
      throw RoutingFailure(RoutingFailureKind.serviceUnreachable, '$e');
    }

    final status = response.statusCode;
    if (status == 429) {
      throw const RoutingFailure(RoutingFailureKind.rateLimited);
    }
    // 403 : clé absente, invalide ou quota dépassé.
    if (status == 403) {
      throw const RoutingFailure(
        RoutingFailureKind.serverError,
        'HTTP 403 (clé TomTom)',
      );
    }
    // 400 : requête rejetée, typiquement aucun itinéraire possible.
    if (status == 400) {
      throw const RoutingFailure(RoutingFailureKind.noRoute);
    }
    if (status != 200) {
      throw RoutingFailure(
        RoutingFailureKind.serverError,
        'HTTP $status',
      );
    }

    return parseTomTom(utf8.decode(response.bodyBytes));
  }

  @override
  Future<NavRoute> route({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async =>
      (await routes(from: from, to: to, via: via, options: options)).first;

  /// Décode une réponse TomTom en [NavRoute], principal en tête.
  ///
  /// Séparé de l'envoi pour être testable sans réseau.
  static List<NavRoute> parseTomTom(String body) {
    final root = jsonDecode(body) as Map<String, dynamic>;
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
    // Géométrie : la concaténation des points de toutes les étapes, dans
    // l'ordre. Les index des sections pointent dans ce tableau.
    final points = <RoutePoint>[];
    for (final leg in (route['legs'] as List?) ?? const []) {
      if (leg is! Map<String, dynamic>) continue;
      for (final p in (leg['points'] as List?) ?? const []) {
        if (p is! Map) continue;
        final lat = (p['latitude'] as num?)?.toDouble();
        final lon = (p['longitude'] as num?)?.toDouble();
        if (lat != null && lon != null) points.add(RoutePoint(lat, lon));
      }
    }
    if (points.length < 2) {
      throw const RoutingFailure(RoutingFailureKind.noRoute);
    }

    final summary = (route['summary'] as Map<String, dynamic>?) ?? const {};
    final totalLength = (summary['lengthInMeters'] as num?)?.toDouble() ?? 0;

    // Manœuvres : une par instruction de guidage. TomTom donne le `message`
    // déjà localisé, l'offset cumulé et l'index du point concerné. La distance
    // et la durée d'une manœuvre se déduisent de l'écart avec la suivante.
    final instructions = <Map<String, dynamic>>[
      for (final i in (route['guidance']?['instructions'] as List?) ?? const [])
        if (i is Map<String, dynamic>) i,
    ];
    final maneuvers = <Maneuver>[];
    for (var k = 0; k < instructions.length; k++) {
      final i = instructions[k];
      final offset = (i['routeOffsetInMeters'] as num?)?.toDouble() ?? 0;
      final time = (i['travelTimeInSeconds'] as num?)?.toDouble() ?? 0;
      final last = k == instructions.length - 1;
      final nextOffset = last
          ? totalLength
          : (instructions[k + 1]['routeOffsetInMeters'] as num?)?.toDouble() ??
              offset;
      final nextTime = last
          ? time
          : (instructions[k + 1]['travelTimeInSeconds'] as num?)?.toDouble() ??
              time;
      final street = i['street'] as String?;
      maneuvers.add(
        Maneuver(
          instruction: (i['message'] as String?) ?? '',
          streetNames: (street == null || street.isEmpty) ? const [] : [street],
          distanceM: (nextOffset - offset).clamp(0, double.infinity).toDouble(),
          duration: Duration(
            seconds: (nextTime - time).clamp(0, double.infinity).round(),
          ),
          beginPointIndex: (i['pointIndex'] as num?)?.toInt() ?? 0,
        ),
      );
    }

    // Sections : péage (présence) et trafic (portions à colorer). Les index
    // bornent des plages du tableau `points`.
    var hasTolls = false;
    final congestion = <CongestionSection>[];
    for (final s in (route['sections'] as List?) ?? const []) {
      if (s is! Map<String, dynamic>) continue;
      final type = s['sectionType'] as String?;
      if (type == 'TOLL_ROAD') {
        hasTolls = true;
      } else if (type == 'TRAFFIC') {
        congestion.add(
          CongestionSection(
            startIndex: (s['startPointIndex'] as num?)?.toInt() ?? 0,
            endIndex: (s['endPointIndex'] as num?)?.toInt() ?? 0,
            severity: (s['magnitudeOfDelay'] as num?)?.toInt() ?? 0,
          ),
        );
      }
    }

    return NavRoute(
      points: points,
      maneuvers: maneuvers,
      distanceM: totalLength,
      duration: Duration(
        seconds: ((summary['travelTimeInSeconds'] as num?)?.toDouble() ?? 0)
            .round(),
      ),
      trafficDelay: Duration(
        seconds: ((summary['trafficDelayInSeconds'] as num?)?.toDouble() ?? 0)
            .round(),
      ),
      hasTolls: hasTolls,
      // TomTom ne marque pas les ferries dans ces sections.
      hasFerries: false,
      congestion: congestion,
    );
  }
}
