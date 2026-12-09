/// Traduction du flux communautaire (live-map) vers les repères de l'app.
///
/// Couche PURE : aucune I/O, aucun `http`, aucun `dart:io`. Elle ne fait que
/// transformer le JSON déjà reçu en intentions de repère. C'est ce qui la rend
/// testable partout et identique sur toutes les plateformes — web, Android, iOS,
/// desktop : le même code Dart tourne, il n'y a pas de dépendance native ici.
///
/// Source : signalements communautaires agrégés uniquement (police, accident,
/// danger, animaux, travaux, route fermée). AUCUNE position d'utilisateur
/// individuel n'est lue — le type `users` n'est jamais demandé.
library;

import '../core/marker_kind.dart';

/// Une alerte telle que la renvoie l'endpoint georss, après `jsonDecode`.
class CommunityAlert {
  const CommunityAlert({
    required this.uuid,
    required this.type,
    required this.subtype,
    required this.lat,
    required this.lon,
    required this.reportedAt,
    this.street,
    this.city,
  });

  final String uuid;
  final String type;
  final String subtype;
  final double lat;
  final double lon;
  final DateTime reportedAt;
  final String? street;
  final String? city;

  /// Parse défensif d'un objet de `alerts[]`. Retourne `null` si l'objet est
  /// inexploitable (coordonnées ou identifiant manquants), ce qui isole un
  /// éventuel changement de forme sans faire tomber tout le flux — la raison
  /// pour laquelle un update de la source ne casse pas l'app.
  static CommunityAlert? tryParse(Map<String, dynamic> j) {
    final loc = j['location'];
    final lon = _num(loc is Map ? loc['x'] : j['lon'] ?? j['lng']);
    final lat = _num(loc is Map ? loc['y'] : j['lat']);
    final uuid = (j['uuid'] ?? j['id'])?.toString();
    if (lat == null || lon == null || uuid == null) return null;

    final ms = _int(j['pubMillis'] ?? j['reportedAt'] ?? j['pub_millis']);
    return CommunityAlert(
      uuid: uuid,
      type: (j['type'] ?? 'MISC').toString(),
      subtype: (j['subtype'] ?? '').toString(),
      lat: lat,
      lon: lon,
      reportedAt: ms != null
          ? DateTime.fromMillisecondsSinceEpoch(ms)
          : DateTime.now(),
      street: j['street']?.toString(),
      city: j['city']?.toString(),
    );
  }

  static double? _num(Object? v) =>
      v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');
  static int? _int(Object? v) =>
      v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');
}

/// Un repère prêt à insérer, issu d'une alerte retenue.
class CommunityMarker {
  const CommunityMarker({
    required this.uuid,
    required this.kind,
    required this.lat,
    required this.lon,
    required this.reportedAt,
  });

  final String uuid;
  final MarkerKind kind;
  final double lat;
  final double lon;
  final DateTime reportedAt;

  /// Clé stockée dans `Marker.note` : identifie un repère venu du flux et
  /// permet de le retrouver au prochain passage (dédoublonnage + disparition).
  String get externalKey => notePrefix + uuid;
}

/// Préfixe qui marque un repère comme externe. Un repère posé à la main par
/// l'utilisateur n'a jamais de note commençant ainsi.
const String notePrefix = 'mmo:';

/// Extrait l'uuid externe d'une note, ou `null` si le repère n'est pas externe.
String? externalUuidOf(String? note) =>
    (note != null && note.startsWith(notePrefix))
        ? note.substring(notePrefix.length)
        : null;

/// Traduit une alerte en catégorie de l'app, ou `null` si elle ne correspond à
/// aucun danger qu'on veut afficher (bavardage, divers, embouteillage — ce
/// dernier viendra plus tard, l'app n'a pas encore de catégorie « trafic »).
MarkerKind? kindForAlert(CommunityAlert a) {
  final sub = a.subtype.toUpperCase();
  switch (a.type.toUpperCase()) {
    case 'POLICE':
      return MarkerKind.police;
    case 'ACCIDENT':
      return MarkerKind.accident;
    case 'ROAD_CLOSED':
    case 'CONSTRUCTION':
      return MarkerKind.roadwork;
    case 'HAZARD':
      if (sub.contains('ANIMAL')) return MarkerKind.animals;
      if (sub.contains('CONSTRUCTION')) return MarkerKind.roadwork;
      if (sub.contains('ICE') ||
          sub.contains('SLIPPERY') ||
          sub.contains('WEATHER')) {
        return MarkerKind.slippery;
      }
      if (sub.contains('POT_HOLE') ||
          sub.contains('OBJECT') ||
          sub.contains('CAR_STOPPED') ||
          sub.contains('ROAD_KILL')) {
        return MarkerKind.obstacle;
      }
      return MarkerKind.hazard;
    default:
      // JAM (embouteillage), CHIT_CHAT, MISC : pas de repère pour l'instant.
      return null;
  }
}

/// Transforme la réponse georss complète (déjà décodée) en intentions de repère.
/// Ignore silencieusement les entrées inexploitables ou hors catégorie.
List<CommunityMarker> intentsFromFeed(Map<String, dynamic> data) {
  final alerts = data['alerts'];
  if (alerts is! List) return const [];
  final out = <CommunityMarker>[];
  for (final raw in alerts) {
    if (raw is! Map) continue;
    final a = CommunityAlert.tryParse(raw.cast<String, dynamic>());
    if (a == null) continue;
    final kind = kindForAlert(a);
    if (kind == null) continue;
    out.add(CommunityMarker(
      uuid: a.uuid,
      kind: kind,
      lat: a.lat,
      lon: a.lon,
      reportedAt: a.reportedAt,
    ));
  }
  return out;
}
