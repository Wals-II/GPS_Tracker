import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/maneuver_type.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/route_progress.dart';

/// Itinéraire droit vers le nord : 3 points espacés de ~111 m chacun.
/// Une géométrie simple rend les attentes vérifiables à la main.
NavRoute straightNorth() => const NavRoute(
      points: [
        RoutePoint(48.8500, 2.2900),
        RoutePoint(48.8510, 2.2900),
        RoutePoint(48.8520, 2.2900),
      ],
      distanceM: 222.4,
      duration: Duration(minutes: 3),
      maneuvers: [
        Maneuver(
          instruction: 'Continuez au nord',
          distanceM: 111.2,
          duration: Duration(seconds: 90),
        ),
        Maneuver(
          instruction: 'Tournez à droite',
          distanceM: 111.2,
          duration: Duration(seconds: 90),
          beginPointIndex: 1,
        ),
        Maneuver(
          instruction: 'Vous êtes arrivé',
          distanceM: 0,
          duration: Duration.zero,
          beginPointIndex: 2,
        ),
      ],
    );

void main() {
  group('projection', () {
    test('un point sur le tracé a un écart nul', () {
      final p = projectOnRoute(
        straightNorth(),
        const RoutePoint(48.8505, 2.2900),
      )!;

      expect(p.deviationM, closeTo(0, 0.5));
      expect(p.segmentIndex, 0);
      expect(p.snapped.lat, closeTo(48.8505, 1e-6));
    });

    test('un point à côté est ramené sur le tracé', () {
      // Décalé de 0,001° en longitude, soit ~73 m à cette latitude.
      final p = projectOnRoute(
        straightNorth(),
        const RoutePoint(48.8505, 2.2910),
      )!;

      expect(p.deviationM, closeTo(73, 6));
      // La projection garde la latitude et revient sur la longitude du tracé.
      expect(p.snapped.lon, closeTo(2.2900, 1e-6));
      expect(p.snapped.lat, closeTo(48.8505, 1e-6));
    });

    test('parcouru et restant se complètent', () {
      final route = straightNorth();
      final p = projectOnRoute(route, const RoutePoint(48.8505, 2.2900))!;

      expect(p.traveledM, closeTo(55.6, 3));
      expect(p.remainingM, closeTo(166.8, 3));
      expect(p.traveledM + p.remainingM, closeTo(222.4, 3));
      expect(p.progressRatio, closeTo(0.25, 0.02));
    });

    test('au départ, tout reste à parcourir', () {
      final p = projectOnRoute(
        straightNorth(),
        const RoutePoint(48.8500, 2.2900),
      )!;
      expect(p.traveledM, closeTo(0, 1));
      expect(p.progressRatio, closeTo(0, 0.01));
    });

    test('la projection ne déborde pas du segment', () {
      // Bien au sud du départ : doit être ramené sur le premier point,
      // pas sur le prolongement de la droite.
      final p = projectOnRoute(
        straightNorth(),
        const RoutePoint(48.8400, 2.2900),
      )!;
      expect(p.snapped.lat, closeTo(48.8500, 1e-6));
      expect(p.traveledM, closeTo(0, 1));
    });

    test('un itinéraire dégénéré ne casse rien', () {
      const single = NavRoute(
        points: [RoutePoint(48.85, 2.29)],
        distanceM: 0,
        duration: Duration.zero,
      );
      expect(projectOnRoute(single, const RoutePoint(48.85, 2.29)), isNull);
    });

    test('fromSegment empêche de revenir en arrière sur une boucle', () {
      // Aller-retour : le point d arrivée repasse exactement au départ.
      const loop = NavRoute(
        points: [
          RoutePoint(48.8500, 2.2900),
          RoutePoint(48.8510, 2.2900),
          RoutePoint(48.8500, 2.2900),
        ],
        distanceM: 222.4,
        duration: Duration(minutes: 3),
      );

      // Sans borne, le point serait attribué au premier segment.
      final naive = projectOnRoute(loop, const RoutePoint(48.8501, 2.2900))!;
      expect(naive.segmentIndex, 0);

      // Borné au retour, il est correctement placé sur le second.
      final guided =
          projectOnRoute(loop, const RoutePoint(48.8501, 2.2900), fromSegment: 1)!;
      expect(guided.segmentIndex, 1);
      expect(guided.traveledM, greaterThan(naive.traveledM));
    });
  });

  group('prochaine manœuvre', () {
    test('sur le premier segment, la manœuvre suivante est la seconde', () {
      final p = projectOnRoute(
        straightNorth(),
        const RoutePoint(48.8505, 2.2900),
      )!;

      expect(p.nextManeuver?.instruction, 'Tournez à droite');
      // Reste 55,6 m jusqu au point d index 1.
      expect(p.distanceToManeuverM, closeTo(55.6, 3));
    });

    test('en approchant, la distance à la manœuvre diminue', () {
      final route = straightNorth();
      final loin = projectOnRoute(route, const RoutePoint(48.8502, 2.2900))!;
      final pres = projectOnRoute(route, const RoutePoint(48.8509, 2.2900))!;

      expect(pres.distanceToManeuverM, lessThan(loin.distanceToManeuverM));
      expect(pres.nextManeuver?.instruction, 'Tournez à droite');
    });

    test('sur le dernier segment, la manœuvre est l arrivée', () {
      final p = projectOnRoute(
        straightNorth(),
        const RoutePoint(48.8515, 2.2900),
      )!;
      expect(p.nextManeuver?.instruction, 'Vous êtes arrivé');
    });
  });

  group('temps restant', () {
    test('à l arrêt, aucune estimation plutôt qu une absurdité', () {
      final p = projectOnRoute(
        straightNorth(),
        const RoutePoint(48.8505, 2.2900),
      )!;
      // À 0,1 m/s, 167 m donneraient une arrivée dans 28 minutes… puis des
      // jours si la vitesse tombe encore. Mieux vaut ne rien dire.
      expect(p.remainingTime(0.1), isNull);
    });

    test('en mouvement, l estimation suit la vitesse observée', () {
      final p = projectOnRoute(
        straightNorth(),
        const RoutePoint(48.8505, 2.2900),
      )!;
      final t = p.remainingTime(10)!;
      expect(t.inSeconds, closeTo(17, 2));
    });
  });

  group('détection de hors-itinéraire', () {
    test('le seuil s élargit avec l incertitude de position', () {
      expect(offRouteThresholdM(0), 40);
      expect(offRouteThresholdM(50), 90);
      // Sans cet élargissement, un fix urbain à ±50 m déclencherait des
      // recalculs en permanence.
      expect(offRouteThresholdM(200), 240);
    });

    test('un écart isolé ne déclenche rien', () {
      final detector = OffRouteDetector();
      final route = straightNorth();

      final far = projectOnRoute(route, const RoutePoint(48.8505, 2.2930))!;
      expect(detector.update(far, 5), isFalse);
      expect(detector.isOffRoute, isFalse);

      // Retour sur le tracé : le compteur repart de zéro.
      final on = projectOnRoute(route, const RoutePoint(48.8505, 2.2900))!;
      expect(detector.update(on, 5), isFalse);
      expect(detector.strikes, 0);
    });

    test('trois écarts consécutifs basculent, une seule fois', () {
      final detector = OffRouteDetector();
      final route = straightNorth();
      final far = projectOnRoute(route, const RoutePoint(48.8505, 2.2930))!;

      expect(detector.update(far, 5), isFalse);
      expect(detector.update(far, 5), isFalse);
      // Le troisième bascule : c est lui qui doit déclencher le recalcul.
      expect(detector.update(far, 5), isTrue);
      expect(detector.isOffRoute, isTrue);

      // Les suivants ne redéclenchent pas : un seul recalcul, pas dix.
      expect(detector.update(far, 5), isFalse);
      expect(detector.update(far, 5), isFalse);
    });

    test('une position imprécise ne déclenche pas au même écart', () {
      final route = straightNorth();
      final far = projectOnRoute(route, const RoutePoint(48.8505, 2.2910))!;
      expect(far.deviationM, closeTo(73, 6));

      final precis = OffRouteDetector();
      for (var i = 0; i < 3; i++) {
        precis.update(far, 5);
      }
      expect(precis.isOffRoute, isTrue, reason: '73 m > seuil 45 m');

      final flou = OffRouteDetector();
      for (var i = 0; i < 5; i++) {
        flou.update(far, 100);
      }
      expect(flou.isOffRoute, isFalse, reason: '73 m < seuil 140 m');
    });

    test('reset relance la détection à zéro', () {
      final detector = OffRouteDetector();
      final far =
          projectOnRoute(straightNorth(), const RoutePoint(48.8505, 2.2930))!;
      for (var i = 0; i < 3; i++) {
        detector.update(far, 5);
      }
      expect(detector.isOffRoute, isTrue);

      detector.reset();
      expect(detector.isOffRoute, isFalse);
      expect(detector.strikes, 0);
    });
  });

  group('détection d arrivée', () {
    RouteProgress remaining(double m) => RouteProgress(
          snapped: const RoutePoint(48.85, 2.29),
          segmentIndex: 0,
          deviationM: 3,
          remainingM: m,
          traveledM: 1000,
        );

    test('proche mais encore en mouvement : on ne fait que passer', () {
      final detector = ArrivalDetector();
      // 15 m de l arrivée, mais à 50 km/h : on traverse, on n arrive pas.
      expect(detector.update(remaining(15), 14), isFalse);
      expect(detector.update(remaining(15), 14), isFalse);
      expect(detector.hasArrived, isFalse);
    });

    test('arrêté mais encore loin : c est un feu rouge', () {
      final detector = ArrivalDetector();
      expect(detector.update(remaining(800), 0), isFalse);
      expect(detector.update(remaining(800), 0), isFalse);
      expect(detector.hasArrived, isFalse);
    });

    test('proche ET arrêté déclenche, une seule fois', () {
      final detector = ArrivalDetector();
      expect(detector.update(remaining(20), 0.5), isFalse,
          reason: 'un seul point ne suffit pas');
      expect(detector.update(remaining(18), 0.3), isTrue);
      expect(detector.hasArrived, isTrue);

      // Les positions suivantes ne redéclenchent pas : une annonce, pas dix.
      expect(detector.update(remaining(15), 0), isFalse);
      expect(detector.update(remaining(12), 0), isFalse);
    });

    test('repartir avant confirmation remet le compteur à zéro', () {
      final detector = ArrivalDetector();
      expect(detector.update(remaining(20), 0), isFalse);
      // On redémarre : ce n était pas une arrivée.
      expect(detector.update(remaining(20), 10), isFalse);
      // Il faut de nouveau deux points consécutifs.
      expect(detector.update(remaining(20), 0), isFalse);
      expect(detector.update(remaining(20), 0), isTrue);
    });

    test('reset réarme pour un nouvel itinéraire', () {
      final detector = ArrivalDetector();
      detector.update(remaining(10), 0);
      detector.update(remaining(10), 0);
      expect(detector.hasArrived, isTrue);

      detector.reset();
      expect(detector.hasArrived, isFalse);
      expect(detector.update(remaining(10), 0), isFalse);
    });
  });

  group('seuil resserré près d une manœuvre', () {
    /// Manœuvre à [code] Valhalla, placée à [toM] mètres devant.
    RouteProgress approaching(int code, double toM, double deviationM) =>
        RouteProgress(
          snapped: const RoutePoint(48.85, 2.29),
          segmentIndex: 0,
          deviationM: deviationM,
          remainingM: 2000,
          traveledM: 100,
          nextManeuver: Maneuver(
            instruction: 'manœuvre',
            distanceM: 100,
            duration: const Duration(seconds: 10),
            typeCode: code,
          ),
          distanceToManeuverM: toM,
        );

    test('une bretelle ratée à 15 m du tracé est détectée', () {
      // Défaut réel : à un échangeur, deux branches distantes de 15 m ne
      // franchissaient jamais la base de 40 m — la mauvaise bretelle passait
      // pour la bonne jusqu au bout.
      expect(
        offRouteThresholdM(
          0,
          nextManeuver: ManeuverType.exitRight,
          distanceToManeuverM: 50,
        ),
        15,
      );
      final detector = OffRouteDetector();
      final off = approaching(20, 50, 18); // 20 = exitRight
      expect(detector.update(off, 0), isFalse);
      expect(detector.update(off, 0), isFalse);
      expect(detector.update(off, 0), isTrue);
    });

    test('une voie parallèle ne déclenche pas sur un tout droit', () {
      // Défaut évité : avec keepRight ou continueStraight, la voie d à côté
      // longe le tracé sur des kilomètres ; un seuil fin y produirait un
      // faux positif permanent.
      for (final type in [
        ManeuverType.continueStraight,
        ManeuverType.keepLeft,
        ManeuverType.keepRight,
      ]) {
        expect(
          offRouteThresholdM(0, nextManeuver: type, distanceToManeuverM: 10),
          40,
          reason: '$type ne doit pas resserrer le seuil',
        );
      }
      final detector = OffRouteDetector();
      final parallel = approaching(23, 10, 18); // 23 = keepRight
      for (var i = 0; i < 5; i++) {
        expect(detector.update(parallel, 0), isFalse);
      }
      expect(detector.isOffRoute, isFalse);
    });

    test('loin de la manœuvre le seuil reste large', () {
      expect(
        offRouteThresholdM(
          0,
          nextManeuver: ManeuverType.left,
          distanceToManeuverM: 300,
        ),
        40,
      );
    });

    test('l incertitude s ajoute même au seuil resserré', () {
      expect(
        offRouteThresholdM(
          25,
          nextManeuver: ManeuverType.roundaboutEnter,
          distanceToManeuverM: 40,
        ),
        40,
      );
    });
  });

  group('garde-fou anti-recalcul en boucle', () {
    RouteProgress off(double deviationM) => RouteProgress(
          snapped: const RoutePoint(48.85, 2.29),
          segmentIndex: 0,
          deviationM: deviationM,
          remainingM: 2000,
          traveledM: 100,
        );

    /// Amène le détecteur au bord du déclenchement puis pousse un point.
    bool fire(OffRouteDetector d, double deviationM, DateTime at) {
      var last = false;
      for (var i = 0; i < 3; i++) {
        last = d.update(off(deviationM), 0, now: at);
      }
      return last;
    }

    final t0 = DateTime.utc(2026, 1, 1, 12);

    test('un second recalcul est retenu pendant quinze secondes', () {
      // Défaut réel : `goTo` appelle `reset()`, donc en ville dense le GPS
      // oscillait entre deux rues et relançait un recalcul toutes les
      // quelques secondes, sans jamais laisser le nouveau tracé s établir.
      final detector = OffRouteDetector();
      expect(fire(detector, 100, t0), isTrue);

      detector.reset();
      expect(
        fire(detector, 100, t0.add(const Duration(seconds: 10))),
        isFalse,
      );
    });

    test('passé le délai de grâce, un nouvel écart déclenche', () {
      final detector = OffRouteDetector();
      expect(fire(detector, 100, t0), isTrue);
      detector.reset();
      expect(
        fire(detector, 100, t0.add(const Duration(seconds: 16))),
        isTrue,
      );
    });

    test('un écart énorme passe outre le délai de grâce', () {
      // Si l on est à plus de trois fois le seuil, c est le recalcul
      // lui-même qui s est trompé : attendre n arrangerait rien.
      final detector = OffRouteDetector();
      expect(fire(detector, 100, t0), isTrue);
      detector.reset();
      expect(fire(detector, 500, t0.add(const Duration(seconds: 2))), isTrue);
    });

    test('resetAll réarme aussi le délai de grâce', () {
      final detector = OffRouteDetector();
      expect(fire(detector, 100, t0), isTrue);
      detector.resetAll();
      expect(fire(detector, 100, t0.add(const Duration(seconds: 1))), isTrue);
    });
  });


  group('arrivée sans ralentir', () {
    RouteProgress remaining(double m) => RouteProgress(
          snapped: const RoutePoint(48.85, 2.29),
          segmentIndex: 0,
          deviationM: 3,
          remainingM: m,
          traveledM: 1000,
        );

    test('passer devant sa destination à 40 km/h déclenche l arrivée', () {
      // Défaut réel : exiger d être lent faisait qu un passage sans
      // ralentir n était jamais confirmé — c est la sortie de route qui
      // prenait la main et lançait un recalcul, parfois un demi-tour.
      final detector = ArrivalDetector();
      expect(detector.update(remaining(30), 11), isFalse);
      expect(detector.update(remaining(8), 11), isFalse);
      // La distance restante repart à la hausse : la destination est
      // derrière nous.
      expect(detector.update(remaining(25), 11), isTrue);
      expect(detector.hasArrived, isTrue);
    });

    test('s éloigner sans être jamais entré dans le rayon ne déclenche rien',
        () {
      final detector = ArrivalDetector();
      expect(detector.update(remaining(300), 11), isFalse);
      expect(detector.update(remaining(500), 11), isFalse);
      expect(detector.hasArrived, isFalse);
    });

    test('le bruit GPS dans le rayon ne suffit pas à conclure au passage',
        () {
      // Quelques mètres de marge : dans le rayon, la distance restante
      // oscille sans qu on ait dépassé quoi que ce soit.
      final detector = ArrivalDetector();
      expect(detector.update(remaining(20), 11), isFalse);
      expect(detector.update(remaining(22), 11), isFalse);
      expect(detector.hasArrived, isFalse);
    });

    test('reset réarme aussi la voie du dépassement', () {
      final detector = ArrivalDetector();
      detector.update(remaining(10), 11);
      expect(detector.update(remaining(40), 11), isTrue);

      detector.reset();
      expect(detector.update(remaining(200), 11), isFalse);
      expect(detector.update(remaining(400), 11), isFalse);
    });
  });

  group('remainingCongestion', () {
    RouteProgress at(int segment) => RouteProgress(
          snapped: const RoutePoint(48.85, 2.29),
          segmentIndex: segment,
          deviationM: 0,
          remainingM: 100,
          traveledM: 100,
        );

    const sections = [
      CongestionSection(startIndex: 0, endIndex: 1, severity: 1), // derrière
      CongestionSection(startIndex: 1, endIndex: 4, severity: 3), // à cheval
      CongestionSection(startIndex: 3, endIndex: 5, severity: 2), // devant
    ];

    test('sans avancement, les sections sont rendues telles quelles', () {
      expect(identical(remainingCongestion(sections, null), sections), isTrue);
    });

    test('réaligne les index sur le tracé restant et écarte le passé', () {
      final out = remainingCongestion(sections, at(2));
      // La section entièrement derrière (end 1 <= 2) disparaît.
      expect(out, hasLength(2));
      // À cheval : début ramené à 0 (position projetée), fin décalée de -2.
      expect(out[0].startIndex, 0);
      expect(out[0].endIndex, 2);
      expect(out[0].severity, 3);
      // Devant : tout décalé de -2.
      expect(out[1].startIndex, 1);
      expect(out[1].endIndex, 3);
      expect(out[1].severity, 2);
    });
  });
}
