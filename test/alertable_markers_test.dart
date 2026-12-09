import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/data/marker_repository.dart';

void main() {
  final now = DateTime.utc(2026, 1, 1, 12);

  Marker police({required Duration age, DateTime? seen, int id = 1}) => Marker(
        id: id,
        lat: 48.0,
        lon: 3.0,
        kind: 'police',
        createdAt: now.subtract(age),
        confirms: 0,
        denies: 0,
        lastSeenAt: seen,
      );

  group('repères montrés sur la carte = repères qui peuvent alerter', () {
    test('une police fraîche est visible', () {
      final markers = [police(age: const Duration(minutes: 5))];
      expect(MarkerRepository.alertableMarkers(markers, now), hasLength(1));
    });

    test('une police de plus de 90 min disparaît de la carte', () {
      // Le défaut signalé : elle restait dessinée, mais l'approche la taisait.
      // Plancher d'alerte = 2 demi-vies (police : 45 min → 90 min).
      final markers = [police(age: const Duration(minutes: 100))];
      expect(MarkerRepository.alertableMarkers(markers, now), isEmpty);
    });

    test('un « toujours là » récent la fait revenir', () {
      // Posée il y a 2 h, mais reconfirmée il y a 5 min : c'est la dernière
      // confirmation qui fait foi, le repère redevient visible et annonçable.
      final markers = [
        police(
          age: const Duration(hours: 2),
          seen: now.subtract(const Duration(minutes: 5)),
        ),
      ];
      expect(MarkerRepository.alertableMarkers(markers, now), hasLength(1));
    });

    test('un repère permanent reste toujours visible', () {
      final school = Marker(
        id: 2,
        lat: 48.0,
        lon: 3.0,
        kind: 'ecole',
        createdAt: now.subtract(const Duration(days: 400)),
        confirms: 0,
        denies: 0,
      );
      expect(MarkerRepository.alertableMarkers([school], now), hasLength(1));
    });
  });
}
