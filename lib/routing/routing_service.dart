import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:google_polyline_algorithm/google_polyline_algorithm.dart';
import 'package:http/http.dart' as http;

import '../core/map_tiles.dart';
import '../core/lane_guidance.dart';
import '../core/route.dart';
import 'routing_failure_kind.dart';

export 'routing_failure_kind.dart';

/// Source d'itinéraires. Deux implémentations : Valhalla, et un faux qui
/// trace une ligne droite pour le mode démo et les tests.
abstract class RoutingService {
  Future<NavRoute> route({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  });

  /// Itinéraire principal **et** ses alternatives, le principal en tête.
  ///
  /// Les alternatives arrivent dans la même réponse que le principal : en
  /// choisir une autre ne coûte aucune requête, ce qui compte face à un
  /// serveur limité à une requête par seconde.
  ///
  /// Repli par défaut sur [route] : une source qui n'en propose qu'une n'a
  /// rien à réécrire.
  Future<List<NavRoute>> routes({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async =>
      [await route(from: from, to: to, via: via, options: options)];
}

/// Erreur de calcul, traduite pour l'interface.
class RoutingFailure implements Exception {
  const RoutingFailure(this.kind, [this.detail]);

  final RoutingFailureKind kind;
  final String? detail;

  String get message => switch (kind) {
        RoutingFailureKind.offline =>
          'Pas de connexion : impossible de calculer un itinéraire.',
        RoutingFailureKind.serviceUnreachable =>
          'Le serveur de calcul est injoignable. Réessaie dans un instant.',
        RoutingFailureKind.noRoute =>
          'Aucun itinéraire trouvé entre ces deux points.',
        RoutingFailureKind.rateLimited =>
          'Serveur de routage saturé. Réessaie dans quelques secondes.',
        RoutingFailureKind.serverError =>
          'Le serveur de routage a répondu une erreur.',
        RoutingFailureKind.timeout => 'Le calcul a pris trop de temps.',
      };

  @override
  String toString() => 'RoutingFailure(${kind.name}${detail == null ? '' : ': $detail'})';
}


/// Client du serveur public Valhalla de FOSSGIS.
///
/// Choisi pour trois raisons vérifiées : c'est le seul moteur libre qui
/// renvoie des phrases de guidage **déjà localisées en français**, ses options
/// péage/autoroute/ferry sont natives, et il n'exige aucune clé d'API.
///
/// ATTENTION — le serveur public est limité à ~1 requête/seconde et interdit
/// l'usage en production. Pour publier, il faut auto-héberger Valhalla
/// (~35 €/mois de VPS) et changer [baseUrl].
class ValhallaRoutingService implements RoutingService {
  ValhallaRoutingService(
    this._client, {
    this.baseUrl = 'https://valhalla1.openstreetmap.de',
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
    final uri = Uri.parse('$baseUrl/route');
    final body =
        jsonEncode(buildRequest(from: from, to: to, via: via, options: options));

    Future<http.Response> send() => _client
        .post(
          uri,
          headers: const {
            'Content-Type': 'application/json',
            // Demandés par la politique d'usage de FOSSGIS. Sans
            // User-Agent, les serveurs communautaires renvoient 403.
            'X-Client-Id': 'gps_tracker',
            'User-Agent': kHttpUserAgent,
          },
          body: body,
        )
        .timeout(timeout);

    // Le serveur public FOSSGIS lâche parfois une connexion (TLS coupé, délai)
    // sur une requête pourtant valide. Un seul réessai transforme ces coupures
    // brèves en non-événement, comme le font les autres GPS, au lieu d'un
    // « serveur injoignable » que le conducteur voit passer.
    http.Response response;
    for (var attempt = 0;; attempt++) {
      try {
        response = await send();
        break;
      } on TimeoutException {
        if (attempt < 1) continue;
        throw const RoutingFailure(RoutingFailureKind.timeout);
      } on SocketException catch (e) {
        // Résolution DNS ou connexion impossible : le réseau lui-même manque.
        // Inutile de réessayer tant qu'il n'y a pas de réseau du tout.
        throw RoutingFailure(RoutingFailureKind.offline, '$e');
      } catch (e) {
        // Tout le reste — poignée de main TLS, réponse malformée, erreur du
        // navigateur — vient plus probablement du service que du réseau.
        // Annoncer « pas de connexion » à quelqu'un qui a quatre barres de 4G
        // le ferait douter de son téléphone et chercher longtemps.
        if (attempt < 1) continue;
        throw RoutingFailure(RoutingFailureKind.serviceUnreachable, '$e');
      }
    }

    if (response.statusCode == 429) {
      throw const RoutingFailure(RoutingFailureKind.rateLimited);
    }
    if (response.statusCode == 400) {
      // Valhalla répond 400 quand aucun chemin n'existe.
      throw const RoutingFailure(RoutingFailureKind.noRoute);
    }
    if (response.statusCode != 200) {
      throw RoutingFailure(
        RoutingFailureKind.serverError,
        'HTTP ${response.statusCode}',
      );
    }

    return parseResponses(utf8.decode(response.bodyBytes));
  }

  @override
  Future<NavRoute> route({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async =>
      (await routes(from: from, to: to, via: via, options: options)).first;

  /// Corps de la requête Valhalla.
  ///
  /// Séparé de l'envoi pour être testable sans réseau : c'est ici que les
  /// préférences utilisateur deviennent des paramètres moteur, et c'est la
  /// partie qu'on casse le plus facilement.
  static Map<String, dynamic> buildRequest({
    required RoutePoint from,
    required RoutePoint to,
    required RouteOptions options,
    List<RoutePoint> via = const [],
  }) {
    // Les curseurs Valhalla vont de 0 (fuir) à 1 (privilégier).
    // 0.5 est le neutre ; on ne pousse jamais à 1, ce qui produirait des
    // détours absurdes pour emprunter une autoroute à tout prix.
    final costingOptions = <String, dynamic>{
      'use_tolls': options.avoidTolls ? 0.0 : 0.5,
      'use_highways': options.avoidHighways ? 0.0 : 0.5,
      'use_ferry': options.avoidFerries ? 0.0 : 0.5,
      if (options.preferShortest) 'shortest': true,
    };

    return {
      'locations': [
        {'lat': from.lat, 'lon': from.lon},
        // Étapes intermédiaires, dans l'ordre : Valhalla optimise le trajet en
        // les respectant comme points de passage obligés, pas en les
        // réordonnant.
        for (final p in via) {'lat': p.lat, 'lon': p.lon},
        {'lat': to.lat, 'lon': to.lon},
      ],
      'costing': options.profile.costing,
      'costing_options': {options.profile.costing: costingOptions},
      'directions_options': {'units': 'kilometers', 'language': 'fr-FR'},
      // polyline6 : 1e-6 degré ~ 0,1 m. polyline5 crée des angles visibles
      // dans les virages serrés.
      'shape_format': 'polyline6',
      // Guidage de voies : sans ce drapeau, aucune manœuvre ne porte de
      // tableau `lanes`. Avec, il apparaît sur les approches à plusieurs voies
      // renseignées dans OSM (`turn:lanes`).
      'turn_lanes': true,
      if (options.alternatives > 0) 'alternates': options.alternatives,
    };
  }

  /// Décode une réponse Valhalla en [NavRoute].
  /// Itinéraire principal seul. Conservé pour les appelants qui n'ont que
  /// faire des alternatives.
  static NavRoute parseResponse(String json) => parseResponses(json).first;

  /// Itinéraire principal puis alternatives, dans l'ordre du serveur.
  ///
  /// Valhalla enveloppe chaque alternative dans son propre objet `trip`, de
  /// structure identique au principal. Leur nombre peut être inférieur à ce
  /// qui a été demandé : deux chemins trop semblables n'en font qu'un.
  static List<NavRoute> parseResponses(String json) {
    final root = jsonDecode(json) as Map<String, dynamic>;
    final trip = root['trip'] as Map<String, dynamic>?;
    if (trip == null) {
      throw const RoutingFailure(RoutingFailureKind.noRoute);
    }

    final out = [_parseTrip(trip)];
    for (final alt in (root['alternates'] as List?) ?? const []) {
      if (alt is! Map<String, dynamic>) continue;
      final altTrip = alt['trip'];
      if (altTrip is! Map<String, dynamic>) continue;
      try {
        out.add(_parseTrip(altTrip));
      } on RoutingFailure {
        // Une alternative illisible ne doit pas faire perdre le principal.
        continue;
      }
    }
    return out;
  }

  /// Contenu d'un panneau de direction, quand le serveur en fournit un.
  ///
  /// Relevé sur FOSSGIS pour une sortie de voie rapide :
  /// `exit_number_elements` « 5 », `exit_branch_elements` « N 12 »,
  /// `exit_toward_elements` « St Quentin en Yvelines », « Rambouillet ».
  /// Ces trois listes sont ce qui est peint sur le panneau ; les lire évite
  /// de dire « tournez à droite » là où le conducteur cherche « sortie 5 ».
  static ManeuverSign? _parseSign(Object? raw) {
    if (raw is! Map) return null;

    List<String> texts(String key) => [
          for (final e in (raw[key] as List?) ?? const [])
            if (e is Map && e['text'] is String) e['text'] as String,
        ];

    final numbers = texts('exit_number_elements');
    final sign = ManeuverSign(
      exitNumber: numbers.isEmpty ? null : numbers.first,
      branches: texts('exit_branch_elements'),
      towards: texts('exit_toward_elements'),
    );
    // Un objet `sign` vide est renvoyé pour presque chaque manœuvre : le
    // garder ferait croire à un panneau là où il n'y en a pas.
    return sign.isEmpty ? null : sign;
  }

  static NavRoute _parseTrip(Map<String, dynamic> trip) {

    final legs = (trip['legs'] as List?) ?? const [];
    if (legs.isEmpty) {
      throw const RoutingFailure(RoutingFailureKind.noRoute);
    }

    final points = <RoutePoint>[];
    final maneuvers = <Maneuver>[];
    var hasTolls = false;
    var hasFerries = false;

    for (final leg in legs.cast<Map<String, dynamic>>()) {
      final offset = points.length;
      final shape = leg['shape'] as String?;
      if (shape != null) {
        points.addAll(
          decodePolyline(shape, accuracyExponent: 6)
              .map((c) => RoutePoint(c[0].toDouble(), c[1].toDouble())),
        );
      }

      for (final m in ((leg['maneuvers'] as List?) ?? const [])
          .cast<Map<String, dynamic>>()) {
        if (m['toll'] == true) hasTolls = true;
        if (m['ferry'] == true) hasFerries = true;
        maneuvers.add(
          Maneuver(
            instruction: (m['instruction'] as String?) ?? '',
            verbalInstruction: m['verbal_pre_transition_instruction'] as String?,
            streetNames:
                ((m['street_names'] as List?) ?? const []).cast<String>(),
            // Valhalla rend les longueurs dans l'unité demandée : km.
            distanceM: ((m['length'] as num?)?.toDouble() ?? 0) * 1000,
            duration: Duration(
              seconds: ((m['time'] as num?)?.toDouble() ?? 0).round(),
            ),
            beginPointIndex: offset + ((m['begin_shape_index'] as int?) ?? 0),
            typeCode: (m['type'] as num?)?.toInt(),
            // « Prenez le rond-point » sans dire laquelle des sorties ne
            // sert à rien. Le serveur donne le compte ; il n'était pas lu.
            roundaboutExit: (m['roundabout_exit_count'] as num?)?.toInt(),
            sign: _parseSign(m['sign']),
            lanes: parseLanes(m['lanes']),
          ),
        );
      }
    }

    if (points.length < 2) {
      throw const RoutingFailure(RoutingFailureKind.noRoute);
    }

    final summary = (trip['summary'] as Map<String, dynamic>?) ?? const {};
    return NavRoute(
      points: points,
      maneuvers: maneuvers,
      distanceM: ((summary['length'] as num?)?.toDouble() ?? 0) * 1000,
      duration: Duration(
        seconds: ((summary['time'] as num?)?.toDouble() ?? 0).round(),
      ),
      hasTolls: hasTolls || summary['has_toll'] == true,
      hasFerries: hasFerries || summary['has_ferry'] == true,
    );
  }
}

/// Trace une ligne droite. Utilisé en mode démo et par les tests.
class FakeRoutingService implements RoutingService {
  FakeRoutingService({this.result, this.error, this.delay = Duration.zero});

  final NavRoute? result;
  final Object? error;
  final Duration delay;

  /// Compteur d'appels : permet d'affirmer qu'un recalcul n'a PAS eu lieu.
  int calls = 0;
  RouteOptions? lastOptions;
  List<RoutePoint>? lastVia;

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
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (error != null) throw error!;
    return result ?? NavRoute.straightLine(from, to);
  }

  /// Alternatives injectables, pour éprouver l'écran de choix sans réseau.
  List<NavRoute>? alternatives;

  @override
  Future<List<NavRoute>> routes({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) async {
    final main = await route(from: from, to: to, via: via, options: options);
    return [main, ...?alternatives];
  }
}
