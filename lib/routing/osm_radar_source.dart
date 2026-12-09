/// Radars du monde entier depuis OpenStreetMap (nœuds `highway=speed_camera`),
/// via l'API Overpass. Couche PURE : parse la réponse déjà décodée, aucun réseau.
///
/// Légal et mondial : OSM est sous licence ODbL (attribution requise, voir la
/// mention dans les réglages). Aucun rapport avec Waze — donc rien qui casse
/// quand Waze change quoi que ce soit.
///
/// La France reste servie par le fichier officiel data.gouv (plus complet et
/// hors-ligne) ; OSM prend le relais partout ailleurs.
library;

import '../core/route.dart' show RoutePoint, distanceBetween;
import '../core/speed_camera.dart';

/// Requête Overpass : tous les radars dans un rayon autour d'un point.
/// `radiusM` ≈ 10 km : de quoi couvrir l'avant du trajet sans réponse énorme.
String overpassQuery({
  required double lat,
  required double lon,
  int radiusM = 10000,
}) =>
    '[out:json][timeout:25];'
    'node(around:$radiusM,$lat,$lon)[highway=speed_camera];'
    'out body;';

/// Requête Overpass : tous les radars le long de l'itinéraire, dans un couloir
/// de `corridorM` mètres de part et d'autre de la polyline — donc TOUS ceux du
/// trajet A→B, quelle que soit la distance, pas seulement autour de la position.
///
/// La polyline est sous-échantillonnée ([_downsample]) : un tracé Valhalla a des
/// centaines de points espacés de quelques mètres, inutiles ici et qui feraient
/// une requête énorme. On garde un point tous les ~400 m, plafonné, ce qui suffit
/// à un couloir de 300 m sans trou.
String overpassQueryAlongRoute(
  List<RoutePoint> route, {
  int corridorM = 300,
  double minSpacingM = 400,
  int maxPoints = 300,
  int timeoutS = 60,
}) {
  final pts = _downsample(route, minSpacingM, maxPoints);
  if (pts.length < 2) {
    return overpassQuery(
      lat: route.first.lat,
      lon: route.first.lon,
      radiusM: corridorM,
    );
  }
  final coords = pts.map((p) => '${p.lat},${p.lon}').join(',');
  return '[out:json][timeout:$timeoutS];'
      'node(around:$corridorM,$coords)[highway=speed_camera];'
      'out body;';
}

/// TOUS les radars du monde, en une requête. `out skel` = identifiant +
/// coordonnées seulement (pas de tags) : ~77 000 nœuds tiennent en quelques Mo,
/// là où `out body` (avec tags) serait bien plus lourd. Suffit à les dessiner ;
/// le type précis n'est pas nécessaire pour un point sur la carte.
String overpassQueryWorld({int timeoutS = 600}) =>
    '[out:json][timeout:$timeoutS];node[highway=speed_camera];out skel;';

/// Comme [overpassQueryAlongRoute], mais pour PLUSIEURS itinéraires (actif +
/// alternatives) en une seule requête : le couloir couvre tous les trajets
/// proposés. Chaque trajet est sous-échantillonné, et le total de points est
/// plafonné à [maxTotal] pour borner la taille de la requête.
String overpassQueryAlongRoutes(
  List<List<RoutePoint>> routes, {
  int corridorM = 300,
  double minSpacingM = 400,
  int maxPointsPerRoute = 200,
  int maxTotal = 400,
  int timeoutS = 90,
}) {
  final coords = <String>[];
  for (final r in routes) {
    if (r.length < 2) continue;
    for (final p in _downsample(r, minSpacingM, maxPointsPerRoute)) {
      coords.add('${p.lat},${p.lon}');
    }
    if (coords.length >= maxTotal) break;
  }
  final joined = coords.take(maxTotal).toList();
  if (joined.length < 2) {
    final first = routes.firstWhere((r) => r.isNotEmpty, orElse: () => const []);
    if (first.isEmpty) return '[out:json][timeout:5];out body;';
    return overpassQuery(
      lat: first.first.lat,
      lon: first.first.lon,
      radiusM: corridorM,
    );
  }
  return '[out:json][timeout:$timeoutS];'
      'node(around:$corridorM,${joined.join(',')})[highway=speed_camera];'
      'out body;';
}

/// Réduit une polyline à un point tous les [minSpacingM] mètres, plafonné à
/// [maxPoints]. Garde toujours le premier et le dernier point.
List<RoutePoint> _downsample(
  List<RoutePoint> pts,
  double minSpacingM,
  int maxPoints,
) {
  if (pts.length < 2) return pts;
  final out = <RoutePoint>[pts.first];
  for (final p in pts.skip(1)) {
    if (distanceBetween(out.last, p) >= minSpacingM) out.add(p);
  }
  if (distanceBetween(out.last, pts.last) > 1) out.add(pts.last);
  if (out.length <= maxPoints) return out;

  final step = (out.length / maxPoints).ceil();
  final capped = <RoutePoint>[];
  for (var i = 0; i < out.length; i += step) {
    capped.add(out[i]);
  }
  if (distanceBetween(capped.last, out.last) > 1) capped.add(out.last);
  return capped;
}

/// Traduit un élément Overpass en [SpeedCamera]. `null` si inexploitable.
SpeedCamera? cameraFromOsm(Map<String, dynamic> el) {
  final lat = _num(el['lat']);
  final lon = _num(el['lon']);
  if (lat == null || lon == null) return null;

  final tags = (el['tags'] is Map)
      ? (el['tags'] as Map).cast<String, dynamic>()
      : const <String, dynamic>{};

  return SpeedCamera(
    id: 'osm:${el['id']}',
    lat: lat,
    lon: lon,
    type: _typeFromTags(tags),
    limitKmh: _maxspeed(tags['maxspeed']),
    road: tags['ref']?.toString() ?? tags['name']?.toString(),
  );
}

/// Toute la réponse Overpass → liste de radars, entrées invalides ignorées.
List<SpeedCamera> radarsFromOverpass(Map<String, dynamic> data) {
  final els = data['elements'];
  if (els is! List) return const [];
  final out = <SpeedCamera>[];
  for (final e in els) {
    if (e is! Map) continue;
    final c = cameraFromOsm(e.cast<String, dynamic>());
    if (c != null) out.add(c);
  }
  return out;
}

// OSM décrit le type de radar de plusieurs façons selon le pays et l'âge du
// nœud : on couvre les tags courants, repli sur « fixe ».
CameraType _typeFromTags(Map<String, dynamic> tags) {
  final t = [
    tags['speed_camera'],
    tags['speed_camera:type'],
    tags['camera:type'],
    tags['enforcement'],
  ].whereType<Object>().map((v) => v.toString().toLowerCase()).join(' ');

  if (t.contains('section') || t.contains('average')) return CameraType.section;
  if (t.contains('red') || t.contains('signal') || t.contains('traffic')) {
    return CameraType.redLight;
  }
  if (t.contains('mobile')) return CameraType.mobile;
  return CameraType.fixed;
}

/// `maxspeed` OSM : souvent "50", parfois "30 mph". On lit la valeur numérique
/// (les mph ne sont pas convertis — l'affichage de la limite reste indicatif).
int? _maxspeed(Object? raw) {
  if (raw == null) return null;
  final m = RegExp(r'\d+').firstMatch(raw.toString());
  return m == null ? null : int.tryParse(m.group(0)!);
}

double? _num(Object? v) =>
    v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');
