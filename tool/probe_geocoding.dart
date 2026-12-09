// Interroge le vrai serveur Photon avec le code de production.
//
//   dart run tool/probe_geocoding.dart
//
// Vérifie que les résultats tombent bien là où on les attend : un faux JSON
// ne peut pas prouver qu'une recherche « Tour Eiffel » renvoie Paris.
import 'dart:io';

import 'package:gps_tracker/core/place.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/routing/geocoding_service.dart';
import 'package:http/http.dart' as http;

/// Un cas : requête, biais de proximité, point attendu, tolérance en km.
typedef Probe = (String query, RoutePoint near, RoutePoint expected, double toleranceKm);

Future<void> main() async {
  final client = http.Client();
  final service = PhotonGeocodingService(client);

  const paris = RoutePoint(48.8584, 2.2945);
  const chamonix = RoutePoint(45.9237, 6.8694);

  const probes = <Probe>[
    ('Tour Eiffel', paris, RoutePoint(48.8584, 2.2945), 2),
    ('Gare de Lyon Paris', paris, RoutePoint(48.8443, 2.3744), 3),
    ('10 rue de Rivoli Paris', paris, RoutePoint(48.8556, 2.3600), 3),
    ('Lyon', paris, RoutePoint(45.7640, 4.8357), 15),
    // Même requête, deux biais : depuis Paris on veut la rue du Mont-Blanc
    // (9e), depuis Chamonix la montagne. C'est la preuve que le paramètre
    // de proximité agit réellement.
    ('Mont Blanc', paris, RoutePoint(48.8730, 2.3340), 4),
    ('Mont Blanc', chamonix, RoutePoint(45.8326, 6.8652), 30),
  ];

  var failures = 0;

  for (final (query, near, expected, toleranceKm) in probes) {
    final results = await service.search(query, near: near);

    if (results.isEmpty) {
      failures++;
      stdout.writeln('${query.padRight(23)} AUCUN RÉSULTAT');
    } else {
      final best = results.first;
      final errorKm = distanceBetween(best.point, expected) / 1000;
      final ok = errorKm <= toleranceKm;
      if (!ok) failures++;
      stdout.writeln(
        '${query.padRight(23)} '
        'biais ${near.lat.toStringAsFixed(1)},${near.lon.toStringAsFixed(1)}  '
        '${ok ? 'OK ' : 'HORS'} '
        'écart ${errorKm.toStringAsFixed(1).padLeft(6)} km  '
        '${results.length} résultats  -> ${_short(best)}',
      );
    }

    // Le serveur public est gratuit : ne pas le marteler.
    await Future<void>.delayed(const Duration(milliseconds: 900));
  }

  client.close();
  stdout.writeln(failures == 0 ? '\nOK' : '\n$failures échec(s)');
  exit(failures == 0 ? 0 : 1);
}

String _short(Place p) {
  final label = p.label;
  return label.length <= 52 ? label : '${label.substring(0, 49)}…';
}
