import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/current_road.dart';
import 'package:gps_tracker/core/route.dart';

void main() {
  const depart = Maneuver(
    instruction: 'Partez sur Rue A.',
    distanceM: 300,
    duration: Duration(seconds: 40),
    streetNames: ['Rue A'],
    beginPointIndex: 0,
  );
  const turn = Maneuver(
    instruction: 'Tournez à droite sur Rue B.',
    distanceM: 200,
    duration: Duration(seconds: 30),
    streetNames: ['Rue B'],
    beginPointIndex: 3,
  );
  const arrive = Maneuver(
    instruction: 'Vous êtes arrivé.',
    distanceM: 0,
    duration: Duration.zero,
    beginPointIndex: 6,
  );
  const route = [depart, turn, arrive];

  test('avant le premier virage : on est sur la voie de départ', () {
    expect(currentRoadName(route, turn), 'Rue A');
  });

  test('après le virage : on est sur la voie de la manœuvre précédente', () {
    // Prochaine = arrivée → voie courante = celle du virage (Rue B).
    expect(currentRoadName(route, arrive), 'Rue B');
  });

  test('sans prochaine manœuvre : voie de départ', () {
    expect(currentRoadName(route, null), 'Rue A');
  });

  test('voie sans nom : rien plutôt qu un bandeau vide', () {
    const sansNom = [
      Maneuver(instruction: 'Partez.', distanceM: 100, duration: Duration.zero),
      Maneuver(
          instruction: 'Arrivée.', distanceM: 0, duration: Duration.zero),
    ];
    expect(currentRoadName(sansNom, sansNom.last), isNull);
  });

  test('liste vide : null', () {
    expect(currentRoadName(const [], null), isNull);
  });
}
