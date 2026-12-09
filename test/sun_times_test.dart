import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/sun_times.dart';

void main() {
  // Paris.
  const lat = 48.8566;
  const lon = 2.3522;

  double hoursUtc(DateTime d) => d.hour + d.minute / 60.0;

  group('lever / coucher (Paris)', () {
    test('solstice d été : lever ~03:47 UTC, coucher ~19:57 UTC', () {
      final t = sunriseSunsetUtc(DateTime.utc(2024, 6, 21, 12), lat, lon);
      expect(hoursUtc(t.sunrise!), closeTo(3.79, 0.4));
      expect(hoursUtc(t.sunset!), closeTo(19.95, 0.4));
    });

    test('solstice d hiver : lever ~07:41 UTC, coucher ~15:56 UTC', () {
      final t = sunriseSunsetUtc(DateTime.utc(2024, 12, 21, 12), lat, lon);
      expect(hoursUtc(t.sunrise!), closeTo(7.68, 0.4));
      expect(hoursUtc(t.sunset!), closeTo(15.93, 0.4));
    });

    test('le coucher est bien plus tard en été qu en hiver', () {
      final ete = sunriseSunsetUtc(DateTime.utc(2024, 6, 21, 12), lat, lon);
      final hiver = sunriseSunsetUtc(DateTime.utc(2024, 12, 21, 12), lat, lon);
      expect(hoursUtc(ete.sunset!), greaterThan(hoursUtc(hiver.sunset!) + 3));
    });
  });

  group('isNight', () {
    test('midi d été : jour', () {
      expect(isNight(DateTime.utc(2024, 6, 21, 12), lat, lon), isFalse);
    });

    test('21 h UTC en été (après coucher) : nuit', () {
      expect(isNight(DateTime.utc(2024, 6, 21, 21), lat, lon), isTrue);
    });

    test('17 h UTC en hiver (après coucher) : nuit', () {
      // En décembre le soleil se couche vers 15:56 UTC : 17 h est déjà nuit,
      // là où l ancienne plage 20 h–7 h l aurait cru en plein jour.
      expect(isNight(DateTime.utc(2024, 12, 21, 17), lat, lon), isTrue);
    });

    test('9 h UTC en été (après lever) : jour', () {
      expect(isNight(DateTime.utc(2024, 6, 21, 9), lat, lon), isFalse);
    });
  });
}
