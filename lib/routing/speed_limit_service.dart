import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/map_tiles.dart';
import '../core/route.dart';
import '../core/speed_limit.dart';

/// Source de limitations de vitesse.
abstract class SpeedLimitService {
  /// Limitation de la route sur laquelle passe [trace].
  ///
  /// Rend `null` quand la donnée est absente d'OpenStreetMap ou que le
  /// serveur ne répond pas : dans les deux cas on ne sait pas, et prétendre
  /// le contraire serait pire que se taire.
  Future<SpeedLimit?> forTrace(List<RoutePoint> trace,
      {String? countryCode});
}

/// Recale la trace sur le réseau routier et lit le `maxspeed` d'OSM.
///
/// Utilise `trace_attributes` de Valhalla, qui fait le recalage côté serveur.
/// Aucune donnée n'est téléchargée ni stockée localement — la question
/// « faut-il des gigaoctets ? » a été tranchée par la mesure : non, une
/// requête HTTP suffit.
///
/// Relevé sur le serveur FOSSGIS, Paris → Versailles : 26 tronçons
/// renseignés sur 31, dont 6 sur 6 en autoroute.
class ValhallaSpeedLimitService implements SpeedLimitService {
  ValhallaSpeedLimitService(this._client);

  final http.Client _client;

  static const _endpoint = 'https://valhalla1.openstreetmap.de';

  /// Le serveur public plafonne à ~1 requête/seconde : une trace courte suffit
  /// à identifier le tronçon courant, et garde la requête légère.
  static const _maxPoints = 12;

  @override
  Future<SpeedLimit?> forTrace(List<RoutePoint> trace,
      {String? countryCode}) async {
    if (trace.length < 2) return null;

    final points = trace.length <= _maxPoints
        ? trace
        : trace.sublist(trace.length - _maxPoints);

    final query = jsonEncode({
      'shape': [
        for (final p in points) {'lat': p.lat, 'lon': p.lon},
      ],
      'costing': 'auto',
      'shape_match': 'map_snap',
      'filters': {
        'attributes': ['edge.speed_limit', 'edge.names'],
        'action': 'include',
      },
    });

    final uri = Uri.parse(
      '$_endpoint/trace_attributes?json=${Uri.encodeComponent(query)}',
    );

    try {
      final response = await _client
          .get(uri, headers: const {'User-Agent': kHttpUserAgent})
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      return parseTraceAttributes(response.body, countryCode: countryCode);
    } catch (_) {
      // Une limitation absente n'empêche pas de conduire : on se tait.
      return null;
    }
  }

  /// Extrait la limitation du **dernier** tronçon reconnu.
  ///
  /// Le dernier, et non le premier : la trace est ordonnée dans le sens de la
  /// marche, donc sa fin est la position actuelle. Seul un `maxspeed` réel
  /// d'OpenStreetMap est retourné ; à défaut, `null`. [countryCode] est
  /// ignoré (conservé pour compatibilité d'interface).
  static SpeedLimit? parseTraceAttributes(String body, {String? countryCode}) {
    final Object? decoded = jsonDecode(body);
    if (decoded is! Map) return null;
    final edges = decoded['edges'];
    if (edges is! List || edges.isEmpty) return null;

    // Le tracé est orienté dans le sens de la marche : son DERNIER tronçon est
    // la route où l'on se trouve. C'est SA limite qu'il faut, pas celle d'un
    // tronçon déjà dépassé — l'ancienne version prenait le premier tronçon
    // renseigné en remontant, et affichait donc la limite d'une route derrière
    // soi dès que la route courante n'était pas taguée. C'était la source des
    // chiffres faux.
    Map? current;
    for (final edge in edges.reversed) {
      if (edge is Map) {
        current = edge;
        break;
      }
    }
    if (current == null) return null;

    final limit = current['speed_limit'];
    if (limit is num && limit > 0) {
      return SpeedLimit(kmh: limit.round(), roadName: _nameOf(current));
    }

    // Tronçon courant sans `maxspeed` : on n'accepte la valeur d'un tronçon
    // précédent QUE s'il porte le même nom de route (même voie, simplement
    // découpée en plusieurs arêtes). Une valeur venue d'une AUTRE route serait
    // fausse — on préfère ne rien afficher. On NE DEVINE JAMAIS à partir du
    // type de route : « 80 » sur un boulevard urbain trompe le conducteur.
    final name = _nameOf(current);
    if (name != null) {
      for (final edge in edges.reversed) {
        if (edge is! Map || _nameOf(edge) != name) continue;
        final l = edge['speed_limit'];
        if (l is num && l > 0) {
          return SpeedLimit(kmh: l.round(), roadName: name);
        }
      }
    }
    return null;
  }

  static String? _nameOf(Map edge) {
    final names = edge['names'];
    return names is List && names.isNotEmpty ? names.first.toString() : null;
  }
}

/// Renvoie ce qu'on lui a donné. Pour les tests et le mode démo hors ligne.
class FakeSpeedLimitService implements SpeedLimitService {
  FakeSpeedLimitService({this.result});

  final SpeedLimit? result;
  int calls = 0;
  List<RoutePoint>? lastTrace;

  @override
  Future<SpeedLimit?> forTrace(List<RoutePoint> trace,
      {String? countryCode}) async {
    calls++;
    lastTrace = trace;
    return result;
  }
}
