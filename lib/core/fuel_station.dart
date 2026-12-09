/// Stations-service (France) avec prix du jour — pur, testable sans réseau.
///
/// Volontairement SANS enseigne ni marque : on affiche des prix, pas une
/// publicité. Le parseur ne lit donc jamais le champ `enseigne`/`nom`, même
/// s'il est présent dans la réponse.
library;

/// Une station-service et ses prix du jour.
///
/// [prices] est indexé par code carburant : `gazole`, `sp95`, `sp98`, `e10`,
/// `e85`, `gplc`. Un carburant absent de la station ne figure tout simplement
/// pas dans la map (jamais de prix nul ou à zéro).
class FuelStation {
  const FuelStation({
    required this.lat,
    required this.lon,
    this.city,
    this.prices = const {},
    this.updatedAt,
  });

  final double lat;
  final double lon;

  /// Ville (`ville` de l'open data). Jamais la marque.
  final String? city;

  /// Prix en €/L par code carburant. Peut être vide.
  final Map<String, double> prices;

  /// Date de la mise à jour la plus récente parmi les carburants, si connue.
  final DateTime? updatedAt;
}

/// Codes carburant lus dans l'open data, dans l'ordre d'affichage.
const List<String> kFuelCodes = ['gazole', 'sp95', 'sp98', 'e10', 'e85', 'gplc'];

/// Libellé lisible d'un code carburant.
String fuelLabel(String code) => switch (code) {
      'gazole' => 'Gazole',
      'sp95' => 'SP95',
      'sp98' => 'SP98',
      'e10' => 'E10',
      'e85' => 'E85',
      'gplc' => 'GPLc',
      _ => code,
    };

/// Transforme un prix brut (num ou chaîne « 1,86 » / « 1.86 ») en double, ou
/// `null` s'il est absent ou illisible. Les zéros/négatifs sont ignorés :
/// l'open data y met parfois 0 pour « non distribué ».
double? _price(dynamic raw) {
  double? v;
  if (raw is num) {
    v = raw.toDouble();
  } else if (raw is String) {
    v = double.tryParse(raw.replaceAll(',', '.'));
  }
  if (v == null || v <= 0) return null;
  return v;
}

/// Parseur de la réponse Opendatasoft (`records[].fields`).
///
/// Jamais d'exception : une entrée mal formée (geom manquant, champ inattendu)
/// est simplement ignorée. Les marques/enseignes ne sont pas lues.
List<FuelStation> parseStationsOds(Map<String, dynamic> json) {
  final records = json['records'];
  if (records is! List) return const [];

  final stations = <FuelStation>[];
  for (final rec in records) {
    if (rec is! Map) continue;
    final fields = rec['fields'];
    if (fields is! Map) continue;

    // geom = [lat, lon] (et NON [lon, lat]).
    final geom = fields['geom'];
    if (geom is! List || geom.length < 2) continue;
    final lat = (geom[0] as num?)?.toDouble();
    final lon = (geom[1] as num?)?.toDouble();
    if (lat == null || lon == null) continue;

    final prices = <String, double>{};
    DateTime? updatedAt;
    for (final code in kFuelCodes) {
      final p = _price(fields['${code}_prix']);
      if (p != null) prices[code] = p;
      final maj = fields['${code}_maj'];
      if (maj is String) {
        final d = DateTime.tryParse(maj);
        if (d != null && (updatedAt == null || d.isAfter(updatedAt))) {
          updatedAt = d;
        }
      }
    }

    final city = fields['ville'];
    stations.add(FuelStation(
      lat: lat,
      lon: lon,
      city: city is String && city.isNotEmpty ? city : null,
      prices: prices,
      updatedAt: updatedAt,
    ));
  }
  return stations;
}
