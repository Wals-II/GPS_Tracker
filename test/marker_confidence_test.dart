import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/marker_confidence.dart';
import 'package:gps_tracker/core/marker_kind.dart';

void main() {
  final t0 = DateTime.utc(2026, 1, 1, 12);

  group('décroissance', () {
    test('un repère qui vient d être posé est pleinement fiable', () {
      expect(confidenceAt(MarkerKind.police, t0, t0), 1);
    });

    test('après une demi-vie, la confiance vaut exactement la moitié', () {
      // Police : 45 minutes. C est la définition même de la demi-vie.
      expect(
        confidenceAt(MarkerKind.police, t0, t0.add(const Duration(minutes: 45))),
        closeTo(0.5, 1e-9),
      );
    });

    test('après deux demi-vies, le quart', () {
      expect(
        confidenceAt(MarkerKind.police, t0, t0.add(const Duration(minutes: 90))),
        closeTo(0.25, 1e-9),
      );
    });

    test('la décroissance est continue, pas un seuil', () {
      // Un repère ne cesse pas d être vrai à un instant précis.
      final a = confidenceAt(MarkerKind.accident, t0, t0.add(const Duration(hours: 1)));
      final b = confidenceAt(MarkerKind.accident, t0, t0.add(const Duration(hours: 2)));
      final c = confidenceAt(MarkerKind.accident, t0, t0.add(const Duration(hours: 3)));
      expect(a, greaterThan(b));
      expect(b, greaterThan(c));
      expect(c, greaterThan(0));
    });

    test('chaque catégorie décroît à son propre rythme', () {
      // Une patrouille se déplace ; des travaux durent des semaines.
      const apresUneHeure = Duration(hours: 1);
      expect(
        confidenceAt(MarkerKind.police, t0, t0.add(apresUneHeure)),
        lessThan(confidenceAt(MarkerKind.roadwork, t0, t0.add(apresUneHeure))),
      );
    });
  });

  group('animaux et stationnement se périment maintenant', () {
    // Ils étaient permanents : une carcasse dégagée ou une place déjà prise
    // restaient à l'écran indéfiniment. Waze les fait expirer, nous aussi.
    test('animaux : demi-vie 3 h, plus alertable après ~6 h', () {
      expect(MarkerKind.animals.isPermanent, isFalse);
      expect(
        confidenceAt(MarkerKind.animals, t0, t0.add(const Duration(hours: 3))),
        closeTo(0.5, 1e-9),
      );
      // Sous le plancher d'alerte (2 demi-vies) au-delà de 6 h.
      expect(worthAlerting(MarkerKind.animals, t0, t0.add(const Duration(hours: 7))), isFalse);
    });

    test('stationnement : demi-vie 30 min, effaçable en quelques heures', () {
      expect(MarkerKind.parking.isPermanent, isFalse);
      expect(
        confidenceAt(MarkerKind.parking, t0, t0.add(const Duration(minutes: 30))),
        closeTo(0.5, 1e-9),
      );
      // Plus d'alerte après 1 h (2 demi-vies), effaçable après ~2 h 30.
      expect(worthAlerting(MarkerKind.parking, t0, t0.add(const Duration(hours: 1, minutes: 5))), isFalse);
      expect(isStale(MarkerKind.parking, t0, t0.add(const Duration(hours: 3))), isTrue);
    });
  });

  group('catégories permanentes', () {
    test('une sortie d école ne se périme jamais', () {
      expect(
        confidenceAt(MarkerKind.school, t0, t0.add(const Duration(days: 3650))),
        1,
      );
    });

    test('un rétrécissement non plus', () {
      expect(MarkerKind.narrow.isPermanent, isTrue);
      expect(
        confidenceAt(MarkerKind.narrow, t0, t0.add(const Duration(days: 365))),
        1,
      );
    });
  });

  group('anomalies d horloge', () {
    test('un repère daté du futur n est pas pénalisé', () {
      // Fuseau changé, horloge système reculée : ce n est pas la faute du
      // repère, et le punir ferait disparaître une information valable.
      expect(
        confidenceAt(MarkerKind.police, t0, t0.subtract(const Duration(days: 1))),
        1,
      );
    });
  });

  group('seuils de décision', () {
    test('on alerte encore à une demi-vie, plus à trois', () {
      expect(worthAlerting(MarkerKind.police, t0, t0.add(const Duration(minutes: 45))), isTrue);
      expect(worthAlerting(MarkerKind.police, t0, t0.add(const Duration(minutes: 135))), isFalse);
    });

    test('une alerte fausse coûte plus qu une alerte manquée', () {
      // Le seuil d alerte est atteint bien avant celui d effacement : on
      // cesse de déranger le conducteur avant de jeter l information.
      expect(kAlertConfidenceFloor, greaterThan(kPruneConfidenceFloor));
    });

    test('un repère très vieux devient effaçable', () {
      expect(isStale(MarkerKind.police, t0, t0.add(const Duration(hours: 1))), isFalse);
      expect(isStale(MarkerKind.police, t0, t0.add(const Duration(hours: 5))), isTrue);
    });

    test('un repère permanent n est jamais effaçable ni tu', () {
      final tresTard = t0.add(const Duration(days: 3650));
      expect(isStale(MarkerKind.school, t0, tresTard), isFalse);
      expect(worthAlerting(MarkerKind.school, t0, tresTard), isTrue);
    });
  });

  group('âge dit en clair', () {
    test('les paliers sont lisibles d un coup d œil', () {
      expect(freshnessLabel(t0, t0), 'à l’instant');
      expect(freshnessLabel(t0, t0.add(const Duration(minutes: 20))), 'il y a 20 min');
      expect(freshnessLabel(t0, t0.add(const Duration(hours: 5))), 'il y a 5 h');
      expect(freshnessLabel(t0, t0.add(const Duration(days: 1))), 'hier');
      expect(freshnessLabel(t0, t0.add(const Duration(days: 4))), 'il y a 4 jours');
      expect(freshnessLabel(t0, t0.add(const Duration(days: 70))), 'il y a 2 mois');
    });

    test('une date future ne produit pas un âge négatif', () {
      expect(freshnessLabel(t0, t0.subtract(const Duration(days: 2))), 'à l’instant');
    });
  });
}
