import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/route_simulator.dart';

/// Ligne droite vers l'est, points espacés de [stepM].
List<RoutePoint> eastLine({int count = 200, double stepM = 10}) {
  const lat = 48.8566, lon = 2.3522;
  const mPerDegLon = 111195 * 0.6585; // cos(48.8566°)
  return [
    for (var i = 0; i < count; i++)
      RoutePoint(lat, lon + (i * stepM) / mPerDegLon),
  ];
}

/// Fait rouler le véhicule et rend toutes les positions.
List<SimFix> drive(RouteSimulator s, {double dt = 1, int maxSteps = 5000}) {
  final out = <SimFix>[];
  for (var i = 0; i < maxSteps && !s.finished; i++) {
    final f = s.advance(dt);
    if (f == null) break;
    out.add(f);
  }
  return out;
}

void main() {
  _demoTargetTests();
  group('cas dégénérés', () {
    test('un itinéraire vide ne fait pas avancer', () {
      expect(RouteSimulator(points: const []).advance(1), isNull);
    });

    test('un seul point ne suffit pas à définir une route', () {
      expect(
        RouteSimulator(points: const [RoutePoint(48.85, 2.35)]).advance(1),
        isNull,
      );
    });

    test('des points confondus ne bloquent pas dans une boucle infinie', () {
      final s = RouteSimulator(
        points: const [RoutePoint(48.85, 2.35), RoutePoint(48.85, 2.35)],
      );
      expect(s.advance(1), isNull);
    });
  });

  group('physique du déplacement', () {
    test('la voiture démarre à l arrêt et accélère progressivement', () {
      final s = RouteSimulator(points: eastLine());
      expect(s.speedMps, 0);

      final first = s.advance(1)!;
      // Un pas d une seconde à 1,8 m/s² : pas de téléportation à 50 km/h.
      expect(first.speedMps, closeTo(1.8, 0.01));

      final second = s.advance(1)!;
      expect(second.speedMps, closeTo(3.6, 0.01));
      expect(second.distanceAlongM, greaterThan(first.distanceAlongM));
    });

    test('sans manœuvre exploitable, l allure se stabilise à 50 km/h', () {
      final s = RouteSimulator(points: eastLine(count: 400));
      drive(s, maxSteps: 40);
      expect(s.speedMps, closeTo(13.9, 0.2));
    });

    test('la vitesse de croisière vient des durées du routage', () {
      // 1000 m en 50 s = 20 m/s = 72 km/h.
      final s = RouteSimulator(
        points: eastLine(count: 300),
        maneuvers: const [
          Maneuver(
            instruction: 'Continuez.',
            distanceM: 1000,
            duration: Duration(seconds: 50),
            typeCode: 8,
          ),
        ],
      );
      drive(s, maxSteps: 60);
      expect(s.speedMps, closeTo(20, 0.5));
    });

    test('une manœuvre absurdement courte ne fait pas exploser la vitesse', () {
      // 500 m en 1 s donnerait 500 m/s : la borne haute doit tenir.
      final s = RouteSimulator(
        points: eastLine(count: 400),
        maneuvers: const [
          Maneuver(
            instruction: 'Continuez.',
            distanceM: 500,
            duration: Duration(seconds: 1),
            typeCode: 8,
          ),
        ],
      );
      drive(s, maxSteps: 80);
      expect(s.speedMps, lessThanOrEqualTo(36.0));
    });
  });

  group('virages', () {
    test('la voiture ralentit avant un virage', () {
      // Virage à gauche au point 150, soit 1500 m du départ.
      final s = RouteSimulator(
        points: eastLine(count: 300),
        maneuvers: const [
          Maneuver(
            instruction: 'Continuez.',
            distanceM: 1500,
            duration: Duration(seconds: 55),
            typeCode: 8,
          ),
          Maneuver(
            instruction: 'Tournez à gauche.',
            distanceM: 1500,
            duration: Duration(seconds: 55),
            beginPointIndex: 150,
            typeCode: 15,
          ),
        ],
      );

      // Pas de 0,25 s : la décélération est bornée à 3 m/s², donc un pas
      // d une seconde à 25 m/s saute 25 m et masque la courbe de freinage.
      double? speedAtCruise;
      double? speedAtTurn;
      while (!s.finished) {
        final f = s.advance(0.25);
        if (f == null) break;
        if (f.distanceAlongM > 600 && f.distanceAlongM < 700) {
          speedAtCruise = f.speedMps;
        }
        if (f.distanceAlongM >= 1498 && f.distanceAlongM <= 1502) {
          speedAtTurn ??= f.speedMps;
        }
      }

      expect(speedAtCruise, isNotNull);
      expect(speedAtTurn, isNotNull);
      expect(
        speedAtTurn!,
        lessThan(speedAtCruise! * 0.3),
        reason: 'arriver à pleine vitesse dans un virage ne simule rien',
      );
      // Moins de 30 km/h au virage. Pas exactement les 4 m/s visés : la
      // décélération est bornée, donc la vitesse réelle reste un pas de
      // simulation au-dessus de la courbe théorique. C est le comportement
      // voulu — un véhicule qui colle à la courbe parfaite freinerait plus
      // fort que ne le permet la physique qu on lui a donnée.
      expect(speedAtTurn, lessThan(8));
      expect(speedAtTurn, greaterThan(2));
    });

    test('une manœuvre qui ne tourne pas ne provoque pas de freinage', () {
      final s = RouteSimulator(
        points: eastLine(count: 300),
        maneuvers: const [
          Maneuver(
            instruction: 'Continuez tout droit.',
            distanceM: 3000,
            duration: Duration(seconds: 110),
            beginPointIndex: 150,
            typeCode: 8,
          ),
        ],
      );
      drive(s, maxSteps: 60);
      expect(s.speedMps, greaterThan(10));
    });
  });

  group('parcours complet', () {
    test('la voiture atteint la fin et s y arrête', () {
      final s = RouteSimulator(points: eastLine(count: 100));
      final fixes = drive(s);

      expect(s.finished, isTrue);
      expect(s.speedMps, 0);
      // 100 points espacés de 10 m : 990 m de tracé.
      expect(fixes.last.distanceAlongM, closeTo(990, 1));
    });

    test('le cap suit la direction du tracé', () {
      final s = RouteSimulator(points: eastLine());
      final f = s.advance(1)!;
      expect(f.headingDeg, closeTo(90, 1));
    });

    test('la position reste sur le tracé', () {
      final s = RouteSimulator(points: eastLine(count: 100));
      for (final f in drive(s)) {
        expect(f.lat, closeTo(48.8566, 1e-9),
            reason: 'une ligne est-ouest ne doit pas dériver en latitude');
      }
    });

    test('speedFactor accélère le déroulé sans changer le trajet', () {
      final slow = RouteSimulator(points: eastLine(count: 100));
      final fast =
          RouteSimulator(points: eastLine(count: 100), speedFactor: 4);

      var slowSteps = 0, fastSteps = 0;
      while (!slow.finished && slowSteps < 5000) {
        slow.advance(1);
        slowSteps++;
      }
      while (!fast.finished && fastSteps < 5000) {
        fast.advance(1);
        fastSteps++;
      }

      expect(fastSteps, lessThan(slowSteps));
      expect(fast.distanceAlongM, closeTo(slow.distanceAlongM, 1));
    });

    test('reset ramène au départ, à l arrêt', () {
      final s = RouteSimulator(points: eastLine());
      drive(s, maxSteps: 20);
      expect(s.distanceAlongM, greaterThan(0));

      s.reset();
      expect(s.distanceAlongM, 0);
      expect(s.speedMps, 0);
    });
  });

  group('itinéraire réaliste', () {
    test('un tracé courbe est parcouru sans à-coup de cap', () {
      // Quart de cercle de 500 m de rayon.
      const lat0 = 48.8566, lon0 = 2.3522;
      const r = 500.0;
      final pts = [
        for (var i = 0; i <= 90; i++)
          RoutePoint(
            lat0 + r * math.sin(i * math.pi / 180) / 111195,
            lon0 + r * (1 - math.cos(i * math.pi / 180)) / (111195 * 0.6585),
          ),
      ];

      final s = RouteSimulator(points: pts);
      double? previous;
      for (final f in drive(s)) {
        if (previous != null) {
          final delta = ((f.headingDeg - previous + 540) % 360) - 180;
          expect(delta.abs(), lessThan(20),
              reason: 'le cap doit tourner progressivement, pas sauter');
        }
        previous = f.headingDeg;
      }
    });
  });

  group('fidélité de la démo', () {
    test('la distance couverte correspond à la vitesse et au temps', () {
      // Sans cette égalité, le compteur affiche une vitesse pendant que le
      // sol défile à une autre : plus rien d observé n est concluant.
      final s = RouteSimulator(points: eastLine(count: 400));
      const dt = 0.25;

      var integrated = 0.0;
      var steps = 0;
      while (!s.finished && steps < 4000) {
        final before = s.speedMps;
        final f = s.advance(dt);
        if (f == null) break;
        // Trapèze : la vitesse varie pendant le pas.
        integrated += (before + s.speedMps) / 2 * dt;
        steps++;
      }

      expect(s.distanceAlongM, closeTo(integrated, 1),
          reason: 'la distance parcourue doit être l intégrale de la '
              'vitesse affichée');
    });

    test('à facteur 1, une heure de route fait une heure de simulation', () {
      final s = RouteSimulator(points: eastLine(count: 400));
      var elapsed = 0.0;
      while (!s.finished && elapsed < 4000) {
        s.advance(1);
        elapsed += 1;
      }
      // 400 points espacés de 10 m : 3990 m. À 13,9 m/s de croisière, un peu
      // plus de 287 s, le temps d accélérer.
      expect(elapsed, closeTo(3990 / 13.9, 20));
    });

    test('un facteur supérieur à 1 rompt la correspondance, sciemment', () {
      // Documente le piège : c est exactement pour cela que la valeur par
      // défaut est 1.
      final s = RouteSimulator(points: eastLine(count: 400), speedFactor: 3);
      const dt = 0.25;
      var integrated = 0.0;
      var steps = 0;
      while (!s.finished && steps < 4000) {
        final before = s.speedMps;
        final f = s.advance(dt);
        if (f == null) break;
        integrated += (before + s.speedMps) / 2 * dt;
        steps++;
      }
      expect(s.distanceAlongM, greaterThan(integrated * 2.5));
    });
  });
}

void _demoTargetTests() {
  group('vitesse cible de démo autour de la limite', () {
    const limit = 25.0; // 90 km/h

    test('tient la limite sur le début du cycle', () {
      // Avant 700 m dans le cycle du kilomètre : pile à la limite.
      expect(demoSpeedTargetMps(limit, 0), closeTo(limit, 1e-9));
      expect(demoSpeedTargetMps(limit, 500), closeTo(limit, 1e-9));
      expect(demoSpeedTargetMps(limit, 699), closeTo(limit, 1e-9));
    });

    test('dépasse franchement la limite sur la fin du cycle', () {
      // Au-delà de 700 m : +12 %, donc au-delà de la marge de 5 % → rouge.
      final over = demoSpeedTargetMps(limit, 800);
      expect(over, greaterThan(limit * 1.05));
      expect(over, closeTo(limit * 1.12, 1e-9));
    });

    test('le dépassement revient à chaque kilomètre', () {
      // Le cycle se répète : la démo repasse au rouge périodiquement.
      expect(demoSpeedTargetMps(limit, 1800), greaterThan(limit * 1.05));
      expect(demoSpeedTargetMps(limit, 1200), closeTo(limit, 1e-9));
    });
  });
}
