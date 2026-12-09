/// Radars / zones de danger — pur, testable sans réseau ni Flutter.
///
/// Deux présentations selon le pays ([LegalProfile]) : en France une **zone de
/// danger** large — 500 m en agglomération, 2 km hors agglomération, 4 km sur
/// autoroute — donc aucune « distance au radar » stockée, on raisonne en
/// entrée/sortie de zone ; ailleurs, la position exacte.
library;

/// Type de radar, tel que l'open data français le nomme.
enum CameraType {
  fixed, // radar fixe
  section, // radar tronçon (vitesse moyenne)
  mobile, // radar mobile / voiture-radar
  redLight, // franchissement de feu rouge
  turret, // tourelle (Mesta Fusion)
  other;

  /// Traduit la valeur `type` du CSV data.gouv.
  static CameraType fromCsv(String? raw) {
    final t = (raw ?? '').toLowerCase();
    // « Radar Vitesse Moyenne » et « Itinéraire » = contrôle sur une distance
    // (tronçon) dans l'open data : à tester AVANT 'vitesse', sinon classés fixe.
    if (t.contains('tronçon') ||
        t.contains('troncon') ||
        t.contains('moyenne') ||
        t.contains('itinéraire') ||
        t.contains('itineraire')) {
      return section;
    }
    if (t.contains('feu')) return redLight;
    if (t.contains('tourelle')) return turret;
    if (t.contains('mobile') || t.contains('voiture')) return mobile;
    if (t.contains('fixe') || t.contains('vitesse')) return fixed;
    return other;
  }
}

/// Profil de présentation, choisi selon le pays.
enum LegalProfile {
  /// France : zone de danger, jamais la position/distance/direction exacte.
  franceDangerZone,

  /// Ailleurs : position et distance exactes autorisées.
  open,
}

/// Un radar, tel qu'on le lit dans l'open data.
class SpeedCamera {
  const SpeedCamera({
    required this.id,
    required this.lat,
    required this.lon,
    required this.type,
    this.limitKmh,
    this.sectionLengthM,
    this.road,
  });

  final String id;
  final double lat;
  final double lon;
  final CameraType type;

  /// Limite pour véhicules légers (`vitesse_vehicules_legers_kmh`).
  final int? limitKmh;

  /// Longueur du tronçon contrôlé, pour un radar de vitesse moyenne.
  final int? sectionLengthM;

  /// Route (`route`), à titre de contexte — jamais annoncée comme distance.
  final String? road;
}

/// Longueur de la zone de danger, en mètres, selon la limite en vigueur.
///
/// Barème français : plus la route est rapide, plus la zone est longue, si
/// bien que le radar exact reste noyé dedans. Un radar tronçon garde sa vraie
/// longueur, qui est publique.
int dangerZoneLengthM(SpeedCamera camera) {
  if (camera.type == CameraType.section && camera.sectionLengthM != null) {
    return camera.sectionLengthM!;
  }
  final limit = camera.limitKmh ?? 0;
  if (limit >= 110) return 4000; // autoroute
  if (limit >= 80) return 2000; // hors agglomération
  return 500; // agglomération
}

/// Décode le CSV « Radars automatiques » de data.gouv.fr.
///
/// Colonnes attendues (ordre indifférent, repérées par leur en-tête) :
/// `id, latitude, longitude, type, route, longueur_troncon_km,
/// vitesse_vehicules_legers_kmh`. Séparateur virgule. Tolérant : une ligne
/// illisible est ignorée plutôt que de faire échouer tout le fichier.
List<SpeedCamera> parseRadarsCsv(String csv) {
  final lines = csv.split(RegExp(r'\r?\n'))..removeWhere((l) => l.trim().isEmpty);
  if (lines.length < 2) return const [];

  final headers = _splitCsvLine(lines.first).map((h) => h.trim()).toList();
  int col(String name) => headers.indexOf(name);

  final iId = col('id');
  final iLat = col('latitude');
  final iLon = col('longitude');
  final iType = col('type');
  final iRoute = col('route');
  final iSection = col('longueur_troncon_km');
  final iLimit = col('vitesse_vehicules_legers_kmh');
  if (iLat < 0 || iLon < 0) return const [];

  final out = <SpeedCamera>[];
  for (final line in lines.skip(1)) {
    final f = _splitCsvLine(line);
    if (f.length <= iLat || f.length <= iLon) continue;
    final lat = double.tryParse(f[iLat].trim());
    final lon = double.tryParse(f[iLon].trim());
    if (lat == null || lon == null) continue;

    double? sectionKm =
        iSection >= 0 && iSection < f.length ? double.tryParse(f[iSection].trim()) : null;

    out.add(SpeedCamera(
      id: iId >= 0 && iId < f.length ? f[iId].trim() : '${out.length}',
      lat: lat,
      lon: lon,
      type: CameraType.fromCsv(iType >= 0 && iType < f.length ? f[iType] : null),
      limitKmh:
          iLimit >= 0 && iLimit < f.length ? int.tryParse(f[iLimit].trim()) : null,
      sectionLengthM: sectionKm != null && sectionKm > 0
          ? (sectionKm * 1000).round()
          : null,
      road: iRoute >= 0 && iRoute < f.length && f[iRoute].trim().isNotEmpty
          ? f[iRoute].trim()
          : null,
    ));
  }
  return out;
}

/// Décode le CSV compact des radars du monde (OpenStreetMap), embarqué dans
/// l'app pour un affichage immédiat et hors-ligne.
///
/// Colonnes fixes : `lat,lon,type,limit`. `type` est un code d'une lettre
/// (`f` fixe, `s` tronçon, `r` feu rouge, `m` mobile). `limit` peut être vide.
/// Format volontairement minimal : ~77 000 lignes doivent rester légères.
List<SpeedCamera> parseWorldRadarsCsv(String csv) {
  final lines = csv.split(RegExp(r'\r?\n'));
  final out = <SpeedCamera>[];
  for (var i = 1; i < lines.length; i++) {
    final line = lines[i];
    if (line.isEmpty) continue;
    final f = line.split(',');
    if (f.length < 2) continue;
    final lat = double.tryParse(f[0]);
    final lon = double.tryParse(f[1]);
    if (lat == null || lon == null) continue;
    out.add(SpeedCamera(
      id: 'osm:${out.length}',
      lat: lat,
      lon: lon,
      type: _worldType(f.length > 2 ? f[2] : 'f'),
      limitKmh: f.length > 3 ? int.tryParse(f[3]) : null,
    ));
  }
  return out;
}

CameraType _worldType(String code) => switch (code) {
      's' => CameraType.section,
      'r' => CameraType.redLight,
      'm' => CameraType.mobile,
      _ => CameraType.fixed,
    };

/// Découpe une ligne CSV en respectant les champs entre guillemets.
List<String> _splitCsvLine(String line) {
  final fields = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') {
      inQuotes = !inQuotes;
    } else if (c == ',' && !inQuotes) {
      fields.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(c);
    }
  }
  fields.add(buffer.toString());
  return fields;
}
