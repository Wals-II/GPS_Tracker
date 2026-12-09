import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/reroute_cue.dart';

void main() {
  group('ce qu on ne dit pas', () {
    test('un detour negligeable ne merite pas un mot', () {
      // Contournement de rue : le conducteur ne le remarquerait meme pas, et
      // le commenter inquieterait pour rien.
      expect(rerouteOutcomeCue(20000, 20200), isNull);
    });

    test('une route plus courte ne se commente pas', () {
      // Personne n a besoin d etre rassure d avoir gagne du chemin.
      expect(rerouteOutcomeCue(20000, 18000), isNull);
      expect(rerouteOutcomeCue(20000, 20000), isNull);
    });

    test('des valeurs absurdes ne produisent pas de phrase', () {
      expect(rerouteOutcomeCue(0, 5000), isNull);
      expect(rerouteOutcomeCue(-10, 5000), isNull);
      expect(rerouteOutcomeCue(double.nan, 5000), isNull);
      expect(rerouteOutcomeCue(1000, double.infinity), isNull);
    });
  });

  group('ce qu on dit', () {
    test('une sortie ratee sur autoroute se dit', () {
      // Le cas qui motive tout : 8 km de plus, l utilisateur doit savoir
      // pourquoi son heure d arrivee vient de bouger.
      final cue = rerouteOutcomeCue(50000, 58000);
      expect(cue, contains('8'));
      expect(cue, contains('kilomètres de plus'));
    });

    test('le seuil absolu rattrape les longs trajets', () {
      // 3 km sur 200 km font 1,5 %, sous le seuil relatif, mais restent
      // trois kilometres de detour.
      expect(rerouteOutcomeCue(200000, 203000), isNotNull);
    });

    test('le seuil relatif rattrape les trajets courts', () {
      // 500 m sur 2 km font 25 % : c est un quart du trajet en plus.
      expect(rerouteOutcomeCue(2000, 2500), isNotNull);
    });

    test('sous le kilometre, on parle en metres', () {
      final cue = rerouteOutcomeCue(2000, 2500);
      expect(cue, contains('500 mètres de plus'));
    });

    test('un kilometre de plus sur dix ne se dit pas', () {
      // 10 % : sous le seuil relatif, et sous les deux kilometres.
      expect(rerouteOutcomeCue(10000, 11000), isNull);
    });

    test('le singulier est respecte', () {
      // 1,2 km sur 3 km : 40 %, donc annonce, et arrondi a 1 km.
      final cue = rerouteOutcomeCue(3000, 4200);
      expect(cue, contains('1 kilomètre de plus'));
      expect(cue, isNot(contains('kilomètres')));
    });

    test('les decimales utilisent une virgule, jamais un point', () {
      // Un point serait lu « point » par certains moteurs de synthese.
      final cue = rerouteOutcomeCue(5000, 6500);
      expect(cue, contains('1,5'));
      expect(cue, isNot(matches(RegExp(r'\d\.\d'))));
    });

    test('au-dela de dix kilometres, on arrondit', () {
      expect(rerouteOutcomeCue(50000, 68400), 'Nouvel itinéraire, 18 kilomètres de plus.');
    });
  });

  test('l annonce de depart est breve', () {
    // Une phrase longue au moment ou l on cherche sa route est une gene.
    expect(kRerouteStartedCue.length, lessThan(40));
    expect(kRerouteStartedCue, endsWith('.'));
  });
}
