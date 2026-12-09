import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/marker_kind.dart';
import 'package:gps_tracker/core/marker_proximity.dart';

/// Repère au nord du point de référence, à la distance voulue.
ProximityMarker northOf(double meters, {int id = 1, String kind = 'danger'}) =>
    ProximityMarker(
      id: id,
      lat: 48.8500 + meters / 111195,
      lon: 2.2900,
      kindId: kind,
    );

GeoSample at({double speed = 0, double? heading, double accuracy = 8}) =>
    GeoSample(
      lat: 48.8500,
      lon: 2.2900,
      accuracyM: accuracy,
      recordedAt: DateTime.utc(2026, 1, 1),
      speedMps: speed,
      headingDeg: heading,
    );

void main() {
  group('rayon d alerte proportionnel à la vitesse', () {
    test('à l arrêt, on n alerte que de très près', () {
      final watcher = ProximityWatcher();
      // Rayon plancher : 150 m.
      expect(watcher.check(at(), [northOf(300)]), isEmpty);
      expect(watcher.check(at(), [northOf(100, id: 2)]), hasLength(1));
    });

    test('à 90 km/h, on alerte bien plus tôt', () {
      final watcher = ProximityWatcher();
      // 25 m/s x 20 s = 500 m, plafonné à 400 m par la catégorie danger.
      expect(watcher.check(at(speed: 25), [northOf(380)]), hasLength(1));
    });

    test('le plafond vient de la catégorie, pas de la vitesse', () {
      // Un accident se signale de 600 m, un danger générique de 400 m :
      // à la même vitesse, le premier alerte plus tôt.
      expect(
        ProximityWatcher()
            .check(at(speed: 40), [northOf(550, kind: 'accident')]),
        hasLength(1),
      );
      expect(
        ProximityWatcher().check(at(speed: 40), [northOf(550)]),
        isEmpty,
        reason: 'un danger générique ne se signale pas à 550 m',
      );
    });

    test('une sortie d école se signale tard, un accident tôt', () {
      // 250 m contre 600 m : le risque scolaire est urbain et lent, le
      // risque accident demande de lever le pied bien avant.
      expect(
        ProximityWatcher().check(at(speed: 30), [northOf(300, kind: 'ecole')]),
        isEmpty,
      );
      expect(
        ProximityWatcher().check(at(speed: 30), [northOf(200, kind: 'ecole')]),
        hasLength(1),
      );
    });
  });

  group('une seule annonce par repère', () {
    test('le même repère n est pas réannoncé en approchant', () {
      final watcher = ProximityWatcher();
      final marker = northOf(120);

      final first = watcher.check(at(), [marker]);
      expect(first.single.speaks, isTrue);

      // Les fixes suivants reviennent pour rafraîchir la distance affichée,
      // mais sans jamais reparler : c'est ce silence qui distingue une carte
      // qui décompte d'une voix qui radote.
      expect(watcher.check(at(), [marker]).single.speaks, isFalse);
      expect(watcher.check(at(), [marker]).single.speaks, isFalse);
    });

    test('s éloigner suffisamment réarme l annonce', () {
      final watcher = ProximityWatcher();
      final marker = northOf(120);
      expect(watcher.check(at(), [marker]), hasLength(1));

      // Repère désormais à plus de 400 m : il redevient annonçable.
      final far = ProximityMarker(
        id: marker.id,
        lat: 48.8500 + 500 / 111195,
        lon: 2.2900,
        kindId: 'danger',
      );
      expect(watcher.check(at(), [far]), isEmpty, reason: 'hors rayon');
      expect(watcher.check(at(), [marker]), hasLength(1),
          reason: 'un aller-retour doit réalerter');
    });

    test('reset réarme tout', () {
      final watcher = ProximityWatcher();
      final marker = northOf(120);
      expect(watcher.check(at(), [marker]), hasLength(1));
      watcher.reset();
      expect(watcher.check(at(), [marker]), hasLength(1));
    });
  });

  group('filtre de cap', () {
    test('un repère droit devant est annoncé', () {
      final watcher = ProximityWatcher();
      // On va vers le nord (0°), le repère est au nord.
      expect(watcher.check(at(heading: 0), [northOf(120)]), hasLength(1));
    });

    test('un repère derrière est ignoré', () {
      final watcher = ProximityWatcher();
      // On va vers le sud (180°), le repère est au nord : dépassé.
      expect(watcher.check(at(heading: 180), [northOf(120)]), isEmpty);
    });

    test('un écart modéré reste annoncé', () {
      final watcher = ProximityWatcher();
      // 50° d écart, sous la tolérance de 70°.
      expect(watcher.check(at(heading: 50), [northOf(120)]), hasLength(1));
    });

    test('sans cap connu, on annonce quand même', () {
      final watcher = ProximityWatcher();
      // À l arrêt le cap est inconnu : mieux vaut une alerte de trop
      // qu un danger tu.
      expect(watcher.check(at(), [northOf(120)]), hasLength(1));
    });

    test('le filtre ne s applique pas de très près', () {
      final watcher = ProximityWatcher();
      // À moins de 30 m, le cap calculé est dominé par le bruit GPS.
      expect(watcher.check(at(heading: 180), [northOf(20)]), hasLength(1));
    });
  });

  group('plusieurs repères', () {
    test('les approches sont triées du plus proche au plus lointain', () {
      final watcher = ProximityWatcher();
      final found = watcher.check(at(speed: 25), [
        northOf(400, id: 1),
        northOf(100, id: 2),
        northOf(250, id: 3),
      ]);

      expect(found.map((a) => a.marker.id).toList(), [2, 3, 1]);
      expect(found.first.distanceM, closeTo(100, 5));
    });

    test('les repères hors rayon sont écartés', () {
      final watcher = ProximityWatcher();
      final found = watcher.check(at(), [
        northOf(100, id: 1),
        northOf(5000, id: 2),
      ]);
      expect(found, hasLength(1));
      expect(found.single.marker.id, 1);
    });
  });

  group('écart angulaire', () {
    test('le passage par zéro ne fait pas un tour complet', () {
      // 350° vers 10° : l écart réel est de 20°, pas de 340°.
      expect(angleDifference(350, 10), closeTo(20, 0.001));
      expect(angleDifference(10, 350), closeTo(-20, 0.001));
      expect(angleDifference(0, 180).abs(), closeTo(180, 0.001));
    });

    test('cap entre deux points', () {
      expect(bearingBetween(48.85, 2.29, 48.86, 2.29), closeTo(0, 0.5));
      expect(bearingBetween(48.85, 2.29, 48.84, 2.29), closeTo(180, 0.5));
      expect(bearingBetween(48.85, 2.29, 48.85, 2.30), closeTo(90, 0.5));
    });
  });

  group('filtre de précision', () {
    test('une position trop imprécise n alerte sur rien', () {
      final watcher = ProximityWatcher();
      // À ±500 m on ne sait pas de quel côté de la rue on est : alerter
      // sur cette base use la confiance sans rien apporter.
      expect(watcher.check(at(accuracy: 500), [northOf(50)]), isEmpty);
    });

    test('une position correcte alerte normalement', () {
      final watcher = ProximityWatcher();
      expect(watcher.check(at(accuracy: 15), [northOf(50)]), hasLength(1));
    });

    test('le seuil est à 100 m par défaut', () {
      expect(ProximityWatcher().check(at(accuracy: 99), [northOf(50)]),
          hasLength(1));
      expect(ProximityWatcher().check(at(accuracy: 101), [northOf(50)]),
          isEmpty);
    });
  });

  group('ce qui peut etre partage', () {
    test('un stationnement et un favori ne quittent jamais l appareil', () {
      // Ils disent ou quelqu un se gare et ou il revient : ce sont des
      // habitudes de deplacement, la donnee la plus re-identifiante qu une
      // app de navigation detienne.
      expect(MarkerKind.parking.shareable, isFalse);
      expect(MarkerKind.favourite.shareable, isFalse);
    });

    test('les dangers de la route sont partageables', () {
      expect(MarkerKind.accident.shareable, isTrue);
      expect(MarkerKind.police.shareable, isTrue);
      expect(MarkerKind.roadwork.shareable, isTrue);
      expect(MarkerKind.hazard.shareable, isTrue);
    });

    test('la regle vit dans la categorie, pas dans l ecran', () {
      // Un oubli d interface ne doit pas pouvoir diffuser ce qui ne doit pas
      // l etre : on verifie que chaque categorie a tranche explicitement.
      final prives =
          MarkerKind.values.where((k) => !k.shareable).map((k) => k.id).toSet();
      expect(prives, {'parking', 'favori'});
    });
  });

  group('peremption des reperes', () {
    final pose = DateTime.utc(2026, 1, 1, 12);

    ProximityMarker aged(DateTime at, {String kind = 'police'}) =>
        ProximityMarker(
          id: 1,
          lat: 48.8500 + 120 / 111195,
          lon: 2.2900,
          kindId: kind,
          createdAt: at,
        );

    test('un signalement frais alerte', () {
      expect(
        ProximityWatcher().check(at(), [aged(pose)], now: pose),
        hasLength(1),
      );
    });

    test('une patrouille vue il y a trois heures ne dit plus rien', () {
      // Police : demi-vie de 45 min. Apres trois heures la confiance est
      // tombee sous le plancher : alerter userait celle des vraies alertes.
      expect(
        ProximityWatcher().check(at(), [aged(pose)],
            now: pose.add(const Duration(hours: 3))),
        isEmpty,
      );
    });

    test('des travaux tiennent bien plus longtemps', () {
      // Demi-vie de 30 jours : deux jours ne les perime pas.
      expect(
        ProximityWatcher().check(at(), [aged(pose, kind: 'travaux')],
            now: pose.add(const Duration(days: 2))),
        hasLength(1),
      );
    });

    test('une sortie d ecole ne se perime jamais', () {
      expect(
        ProximityWatcher().check(at(), [aged(pose, kind: 'ecole')],
            now: pose.add(const Duration(days: 3650))),
        hasLength(1),
      );
    });

    test('un repere sans date est traite comme frais', () {
      // Faute de pouvoir conclure, on prefere alerter.
      expect(ProximityWatcher().check(at(), [northOf(120)]), hasLength(1));
    });
  });

  group('machine a etats de zone', () {
    /// Repere accident : declenchement a 600 m, coeur de 100 m.
    ProximityMarker accident() => const ProximityMarker(
          id: 7,
          lat: 48.8500 + 600 / 111195,
          lon: 2.2900,
          kindId: 'accident',
        );

    /// Position a [metres] au sud du repere, donc en approche par le sud.
    GeoSample approachingFrom(double metres, {double speed = 25}) => GeoSample(
          lat: 48.8500 + (600 - metres) / 111195,
          lon: 2.2900,
          accuracyM: 8,
          recordedAt: DateTime.utc(2026, 1, 1),
          speedMps: speed,
          headingDeg: 0,
        );

    test('entrer dans le rayon annonce une fois, et une seule', () {
      final w = ProximityWatcher();
      final m = accident();

      final first = w.check(approachingFrom(500), [m]);
      expect(first, hasLength(1));
      expect(first.single.zone, ZoneState.approaching);
      expect(first.single.speaks, isTrue, reason: 'la premiere entree parle');

      // Toujours en approche : la distance est renvoyee pour la carte, mais
      // plus aucune approche ne parle.
      final a400 = w.check(approachingFrom(400), [m]);
      expect(a400.single.speaks, isFalse);
      expect(a400.single.distanceM, closeTo(400, 5),
          reason: 'la distance se met a jour');
      final a200 = w.check(approachingFrom(200), [m]);
      expect(a200.single.speaks, isFalse);
      expect(a200.single.distanceM, closeTo(200, 5));
    });

    test('la distance decompte a chaque fix, sans jamais reparler', () {
      // Le defaut corrige : la carte figeait « dans 99 m » au lieu de
      // compter a rebours.
      final w = ProximityWatcher();
      final m = accident();
      final distances = <double>[];
      var paroles = 0;
      for (final loin in [500.0, 420.0, 340.0, 260.0, 180.0]) {
        final r = w.check(approachingFrom(loin), [m]);
        if (r.isNotEmpty) {
          distances.add(r.single.distanceM);
          if (r.single.speaks) paroles++;
        }
      }
      // La distance decroit strictement.
      for (var i = 1; i < distances.length; i++) {
        expect(distances[i], lessThan(distances[i - 1]));
      }
      expect(paroles, 1, reason: 'une seule annonce vocale pour tout le trajet');
    });

    test('entrer dans le coeur se signale sans reparler', () {
      final w = ProximityWatcher();
      final m = accident();
      w.check(approachingFrom(500), [m]);

      final inside = w.check(approachingFrom(60), [m]);
      expect(inside, hasLength(1));
      expect(inside.single.zone, ZoneState.inside);
      expect(inside.single.speaks, isFalse,
          reason: 'trois annonces pour un seul danger, ce serait du bruit');
    });

    test('la carte tient dans le coeur jusqu au depassement', () {
      // Le defaut corrige : une fois dans le coeur, plus aucune approche
      // n'etait renvoyee, la carte s'effaçait sur son minuteur avant meme
      // qu'on soit passe. Elle doit rester, en silence, jusqu'a la sortie.
      final w = ProximityWatcher();
      final m = accident();
      w.check(approachingFrom(500), [m]); // premiere annonce
      w.check(approachingFrom(60), [m]); // entree dans le coeur

      // Toujours dans le coeur : distance rafraichie, sans reparler.
      for (final d in [50.0, 30.0, 10.0]) {
        final r = w.check(approachingFrom(d), [m]);
        expect(r, hasLength(1));
        expect(r.single.zone, ZoneState.inside);
        expect(r.single.speaks, isFalse);
        expect(r.single.distanceM, closeTo(d, 5));
      }

      // On depasse enfin : signale une fois « sorti », puis plus rien.
      final left = w.check(approachingFrom(200), [m]);
      expect(left.single.zone, ZoneState.left);
    });

    test('faire taire un repere confirme arrete la boucle', () {
      // Le defaut : confirmer « toujours la » relançait le rafraichissement
      // de distance a chaque fix, la carte reapparaissait sans fin.
      final w = ProximityWatcher();
      final m = accident();
      w.check(approachingFrom(500), [m]); // entree
      w.check(approachingFrom(60), [m]); // dans le coeur

      w.silence(m.id); // l'utilisateur a repondu

      // Toujours au meme endroit : plus rien, tant qu'on n'est pas parti.
      expect(w.check(approachingFrom(60), [m]), isEmpty);
      expect(w.check(approachingFrom(50), [m]), isEmpty);

      // S'eloigner franchement (au-dela du rearmement) puis revenir : la
      // question se rouvre.
      w.check(approachingFrom(700), [m]);
      final back = w.check(approachingFrom(500), [m]);
      expect(back.single.speaks, isTrue);
    });

    test('sortir du coeur se signale, une fois', () {
      final w = ProximityWatcher();
      final m = accident();
      w.check(approachingFrom(500), [m]);
      w.check(approachingFrom(60), [m]);

      final left = w.check(approachingFrom(-150), [m]);
      expect(left, hasLength(1));
      expect(left.single.zone, ZoneState.left);
      expect(left.single.speaks, isFalse);

      // Une seule fois : on ne repete pas une fin d alerte.
      expect(w.check(approachingFrom(-200), [m]), isEmpty);
    });

    test('la jauge d approche se remplit en approchant', () {
      // A 25 m/s le rayon effectif vaut 500 m, pas les 600 m de la
      // categorie : c est le plus petit des deux qui s applique.
      final w = ProximityWatcher();
      final loin = w.check(approachingFrom(450), [accident()]).single;
      expect(loin.zonePercent, lessThan(30));

      final w2 = ProximityWatcher();
      final pres = w2.check(approachingFrom(150), [accident()]).single;
      expect(pres.zonePercent, greaterThan(70));
      expect(pres.zonePercent, lessThanOrEqualTo(100));
    });

    test('arriver directement dans le coeur alerte quand meme', () {
      // Repere pose juste devant, ou fix qui saute : mieux vaut une alerte
      // tardive que pas d alerte.
      final w = ProximityWatcher();
      final found = w.check(approachingFrom(50), [accident()]);
      expect(found, hasLength(1));
      expect(found.single.speaks, isTrue);
    });

    test('s eloigner assez rearme tout le cycle', () {
      final w = ProximityWatcher();
      final m = accident();
      expect(w.check(approachingFrom(500), [m]), hasLength(1));
      // Au-dela du rayon de rearmement.
      w.check(approachingFrom(-500), [m]);
      final again = w.check(approachingFrom(500), [m]);
      expect(again, hasLength(1));
      expect(again.single.zone, ZoneState.approaching);
    });

    test('reset rearme aussi', () {
      final w = ProximityWatcher();
      final m = accident();
      expect(w.check(approachingFrom(500), [m]), hasLength(1));
      w.reset();
      expect(w.check(approachingFrom(500), [m]), hasLength(1));
    });
  });
}
