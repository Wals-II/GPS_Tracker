import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/dead_reckoning.dart';
import 'package:gps_tracker/core/route.dart';

VehicleEstimate at(double lat, double lon,
        {double bearing = 0, double speed = 0}) =>
    VehicleEstimate(
        lat: lat, lon: lon, bearingDeg: bearing, speedMps: speed);

double metresBetween(VehicleEstimate a, VehicleEstimate b) =>
    distanceBetween(RoutePoint(a.lat, a.lon), RoutePoint(b.lat, b.lon));

void main() {
  group('navigation a l estime', () {
    test('a l arret, le marqueur ne derive pas', () {
      // Le bruit de vitesse d un GPS immobile vaut quelques dixiemes de m/s.
      // L integrer ferait avancer une voiture garee.
      final still = at(48.85, 2.29, speed: 0.2);
      final after = deadReckon(still, 10);
      expect(metresBetween(still, after), 0);
    });

    test('en mouvement, on avance de vitesse fois temps', () {
      final start = at(48.85, 2.29, bearing: 0, speed: 10);
      final after = deadReckon(start, 2);
      expect(metresBetween(start, after), closeTo(20, 0.1));
      expect(after.lat, greaterThan(start.lat));
    });

    test('la direction suit le cap', () {
      final east = deadReckon(at(48.85, 2.29, bearing: 90, speed: 10), 3);
      expect(east.lon, greaterThan(2.29));
      expect(east.lat, closeTo(48.85, 1e-6));

      final south = deadReckon(at(48.85, 2.29, bearing: 180, speed: 10), 3);
      expect(south.lat, lessThan(48.85));
    });

    test('un pas nul ou negatif ne bouge rien', () {
      final s = at(48.85, 2.29, speed: 10);
      expect(metresBetween(s, deadReckon(s, 0)), 0);
      expect(metresBetween(s, deadReckon(s, -1)), 0);
    });
  });

  group('poursuite de la cible', () {
    test('apres une constante de temps, environ 63 % de l ecart', () {
      final e = at(0, 0);
      final target = at(0, 1);
      final after = chase(e, target, 0.45);
      expect(after.lon, closeTo(0.632, 0.01));
    });

    test('apres cinq constantes, plus de 99 %', () {
      final after = chase(at(0, 0), at(0, 1), 0.45 * 5);
      expect(after.lon, greaterThan(0.99));
    });

    test('jamais un saut : un seul pas ne rattrape pas tout', () {
      // C est toute la raison d etre de la poursuite : un recalage brutal
      // ferait bondir le marqueur, parfois en arriere.
      final after = chase(at(0, 0), at(0, 1), 0.05);
      expect(after.lon, lessThan(0.2));
      expect(after.lon, greaterThan(0));
    });

    test('le cap prend le chemin le plus court', () {
      // 350 vers 10 : vingt degres, pas trois cent quarante.
      final after = chase(at(0, 0, bearing: 350), at(0, 0, bearing: 10), 10);
      expect(after.bearingDeg, closeTo(10, 1));
    });

    test('le cap ne fait pas un tour complet en passant par zero', () {
      var e = at(0, 0, bearing: 350);
      final target = at(0, 0, bearing: 10);
      final seen = <double>[];
      for (var i = 0; i < 40; i++) {
        e = chase(e, target, 0.05);
        seen.add(e.bearingDeg);
      }
      // Aucun cap intermediaire ne doit tomber au milieu du cercle.
      expect(seen.where((b) => b > 90 && b < 270), isEmpty);
    });

    test('un pas nul laisse l estimation en place', () {
      final e = at(1, 2, bearing: 30, speed: 5);
      final same = chase(e, at(9, 9, bearing: 200, speed: 40), 0);
      expect(same.lat, e.lat);
      expect(same.bearingDeg, e.bearingDeg);
    });
  });

  group('boucle complete', () {
    test('sur une trajectoire rectiligne, on n recule jamais', () {
      // Le defaut le plus visible d un recalage mal fait : le marqueur
      // repart en arriere a chaque fix.
      var estimate = at(48.85, 2.29, bearing: 90, speed: 14);
      var fix = estimate;
      final origin = estimate;

      var lastDistance = 0.0;
      for (var second = 0; second < 20; second++) {
        // Un vrai fix chaque seconde, dix pas d affichage entre deux.
        fix = deadReckon(fix, 1);
        for (var k = 0; k < 10; k++) {
          estimate = stepEstimate(
            estimate: estimate,
            lastFix: fix,
            secondsSinceFix: k * 0.1,
            dtSeconds: 0.1,
          );
          final d = metresBetween(origin, estimate);
          expect(d, greaterThanOrEqualTo(lastDistance - 0.01),
              reason: 'le marqueur ne doit jamais reculer');
          lastDistance = d;
        }
      }
      expect(lastDistance, greaterThan(200));
    });

    test('l estimation reste proche du fix reel', () {
      // Fluide ne doit pas vouloir dire faux : l ecart avec la position
      // reelle doit rester de l ordre du metre, pas de la dizaine.
      var estimate = at(48.85, 2.29, bearing: 90, speed: 14);
      var fix = estimate;
      var worst = 0.0;

      for (var second = 0; second < 30; second++) {
        fix = deadReckon(fix, 1);
        for (var k = 0; k < 10; k++) {
          estimate = stepEstimate(
            estimate: estimate,
            lastFix: fix,
            secondsSinceFix: k * 0.1,
            dtSeconds: 0.1,
          );
        }
        final truth = deadReckon(fix, 1);
        worst = worst > metresBetween(truth, estimate)
            ? worst
            : metresBetween(truth, estimate);
      }
      expect(worst, lessThan(20));
    });

    test('un arret est suivi : l estimation s immobilise', () {
      var estimate = at(48.85, 2.29, bearing: 90, speed: 14);
      final stopped = at(48.851, 2.292, bearing: 90, speed: 0);

      for (var k = 0; k < 200; k++) {
        estimate = stepEstimate(
          estimate: estimate,
          lastFix: stopped,
          secondsSinceFix: k * 0.05,
          dtSeconds: 0.05,
        );
      }
      expect(metresBetween(estimate, stopped), lessThan(0.5));
      expect(estimate.speedMps, closeTo(0, 0.01));
    });
  });

  group('ce qu on sait vraiment de la position', () {
    test('une mesure recente ne se commente pas', () {
      // Sinon un avertissement clignoterait a chaque pont.
      expect(confidenceFor(0), FixConfidence.fresh);
      expect(confidenceFor(19.9), FixConfidence.fresh);
    });

    test('passe vingt secondes, la position est avouee estimee', () {
      // Duree d un tunnel urbain ordinaire : au-dela, le silence devient un
      // mensonge par omission.
      expect(confidenceFor(20), FixConfidence.estimated);
      expect(confidenceFor(44.9), FixConfidence.estimated);
    });

    test('passe quarante-cinq secondes, on ne pretend plus savoir', () {
      // A 90 km/h cela fait plus d un kilometre d erreur possible si une
      // bretelle a ete prise entre-temps.
      expect(confidenceFor(45), FixConfidence.lost);
      expect(confidenceFor(600), FixConfidence.lost);
    });

    test('une valeur aberrante ne fait pas paniquer l affichage', () {
      expect(confidenceFor(double.nan), FixConfidence.fresh);
      expect(confidenceFor(-5), FixConfidence.fresh);
    });
  });

  group('reprise apres coupure', () {
    test('le rythme normal ne declenche jamais de resynchronisation', () {
      expect(shouldResync(1), isFalse);
      expect(shouldResync(9.9), isFalse);
    });

    test('une longue absence impose de se replacer d un coup', () {
      // Onglet revenu au premier plan, telephone deverrouille, appel fini :
      // converger depuis une position vieille de plusieurs minutes ferait
      // glisser le marqueur a travers la ville.
      expect(shouldResync(10.1), isTrue);
      expect(shouldResync(300), isTrue);
    });

    test('une duree inexploitable vaut resynchronisation', () {
      expect(shouldResync(double.nan), isTrue);
      expect(shouldResync(double.infinity), isTrue);
    });
  });
}
