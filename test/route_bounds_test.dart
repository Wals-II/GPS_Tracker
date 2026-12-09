import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/route_bounds.dart';

void main() {
  test('emprise = min/max des points', () {
    final b = routeBounds(const [
      RoutePoint(48.85, 2.29),
      RoutePoint(48.87, 2.35),
      RoutePoint(48.80, 2.31),
    ])!;
    expect(b.south, 48.80);
    expect(b.north, 48.87);
    expect(b.west, 2.29);
    expect(b.east, 2.35);
  });

  test('liste vide → null', () {
    expect(routeBounds(const []), isNull);
  });

  test('un trajet urbain vaut le pré-cache', () {
    // ~2 km de diagonale : bien sous le plafond.
    final b = routeBounds(const [
      RoutePoint(48.8500, 2.2900),
      RoutePoint(48.8600, 2.3100),
    ])!;
    expect(worthPrefetching(b), isTrue);
  });

  test('un trajet immense ne se pré-cache pas (disque/batterie)', () {
    // Paris → Marseille : des centaines de km, largement au-dessus du plafond.
    final b = routeBounds(const [
      RoutePoint(48.85, 2.35),
      RoutePoint(43.30, 5.37),
    ])!;
    expect(worthPrefetching(b), isFalse);
  });
}
