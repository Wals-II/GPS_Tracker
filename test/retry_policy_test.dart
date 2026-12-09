import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/retry_policy.dart';
import 'package:gps_tracker/routing/routing_failure_kind.dart';

void main() {
  group('ce qui se rattrape seul', () {
    test('une saturation attend au-dela de la fenetre du serveur', () {
      // FOSSGIS limite a environ une requete par seconde : reessayer avant
      // reproduirait le meme refus.
      expect(retryDelayFor(RoutingFailureKind.rateLimited, 0),
          const Duration(seconds: 2));
    });

    test('un depassement de delai est souvent un alea isole', () {
      expect(retryDelayFor(RoutingFailureKind.timeout, 0),
          const Duration(seconds: 1));
    });
  });

  group('ce qui ne se rattrape pas', () {
    test('aucun chemin ne devient pas un chemin en reessayant', () {
      expect(retryDelayFor(RoutingFailureKind.noRoute, 0), isNull);
    });

    test('reseau coupe et serveur injoignable rendent la main', () {
      // A cette echelle de temps ce ne sont pas des aleas : insister en
      // silence laisserait le conducteur rouler a l aveugle en croyant que
      // l app travaille.
      expect(retryDelayFor(RoutingFailureKind.offline, 0), isNull);
      expect(retryDelayFor(RoutingFailureKind.serviceUnreachable, 0), isNull);
      expect(retryDelayFor(RoutingFailureKind.serverError, 0), isNull);
    });
  });

  group('un seul rattrapage, jamais une boucle', () {
    test('le deuxieme essai rend la main', () {
      expect(retryDelayFor(RoutingFailureKind.rateLimited, 1), isNull);
      expect(retryDelayFor(RoutingFailureKind.timeout, 1), isNull);
    });

    test('aucun type ne boucle, quel que soit le compteur', () {
      for (final kind in RoutingFailureKind.values) {
        for (var attempt = 1; attempt < 5; attempt++) {
          expect(retryDelayFor(kind, attempt), isNull,
              reason: '$kind au tour $attempt');
        }
      }
    });
  });
}
