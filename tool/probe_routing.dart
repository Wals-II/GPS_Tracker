// Interroge le vrai serveur Valhalla avec le code de production.
//
//   dart run tool/probe_routing.dart
//
// Ce n'est pas un test : il dépend du réseau et d'un serveur public limité à
// ~1 requête/seconde. Il sert à prouver que la requête et le décodage
// fonctionnent contre l'API réelle, ce qu'un faux JSON ne peut pas montrer.
import 'dart:io';

import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/routing/routing_service.dart';
import 'package:http/http.dart' as http;

Future<void> main() async {
  final client = http.Client();
  final service = ValhallaRoutingService(client);

  // Paris -> Lyon : l A6 est à péage, donc c est le trajet où l option
  // « éviter les péages » DOIT changer le résultat. Un trajet urbain sans
  // péage ne prouverait rien.
  const eiffel = RoutePoint(48.8584, 2.2945);
  const lyon = RoutePoint(45.7640, 4.8357);
  // Les profils lents ont besoin d une distance sensée : Valhalla refuse
  // un itinéraire cyclable de 500 km, et il a raison.
  const arcDeTriomphe = RoutePoint(48.8738, 2.2950);

  const cases = <String, (RoutePoint, RoutePoint, RouteOptions)>{
    'voiture, par défaut': (eiffel, lyon, RouteOptions()),
    'voiture, éviter les péages': (eiffel, lyon, RouteOptions(avoidTolls: true)),
    'voiture, éviter les autoroutes':
        (eiffel, lyon, RouteOptions(avoidHighways: true)),
    'voiture, le plus court': (eiffel, lyon, RouteOptions(preferShortest: true)),
    'vélo (trajet court)':
        (eiffel, arcDeTriomphe, RouteOptions(profile: RouteProfile.bicycle)),
    'à pied (trajet court)':
        (eiffel, arcDeTriomphe, RouteOptions(profile: RouteProfile.pedestrian)),
  };

  var failures = 0;

  for (final entry in cases.entries) {
    try {
      final (from, to, options) = entry.value;
      final route = await service.route(from: from, to: to, options: options);

      final coherent = (polylineLength(route.points) - route.distanceM).abs() <
          route.distanceM * 0.05;

      stdout.writeln(
        '${entry.key.padRight(32)} '
        '${route.distanceLabel.padLeft(9)}  '
        '${route.durationLabel.padLeft(8)}  '
        '${route.points.length.toString().padLeft(5)} pts  '
        '${route.maneuvers.length.toString().padLeft(3)} manœuvres'
        '${route.hasTolls ? '  [péage]' : ''}'
        '${coherent ? '' : '  <<< polyligne incohérente'}',
      );

      // Preuve que le code de manœuvre arrive réellement du serveur : le
      // gabarit de test ne peut pas le montrer.
      final codes = route.maneuvers
          .map((m) => m.typeCode)
          .whereType<int>()
          .toSet()
          .toList()
        ..sort();
      if (codes.isEmpty) {
        failures++;
        stdout.writeln('${' ' * 34}AUCUN code de manœuvre reçu');
      } else {
        stdout.writeln('${' ' * 34}codes reçus : ${codes.join(', ')}');
      }

      final spoken = route.maneuvers
          .map((m) => m.verbalInstruction)
          .whereType<String>()
          .firstOrNull;
      if (spoken != null) {
        stdout.writeln('${' ' * 34}voix : "$spoken"');
      }
      if (!coherent) failures++;
    } on RoutingFailure catch (e) {
      failures++;
      stdout.writeln('${entry.key.padRight(32)} ÉCHEC : ${e.kind.name}');
    }

    // Le serveur public FOSSGIS est limité à ~1 req/s.
    await Future<void>.delayed(const Duration(milliseconds: 1200));
  }

  client.close();
  stdout.writeln(failures == 0 ? '\nOK' : '\n$failures échec(s)');
  exit(failures == 0 ? 0 : 1);
}
