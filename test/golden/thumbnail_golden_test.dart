import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/app.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/features/trips/route_thumbnail.dart';

/// Les vignettes sont du dessin sur canvas : aucun test de widget ne dit si
/// la forme du tracé est reconnaissable. Seule l'image le montre.
void main() {
  List<GeoSample> path(List<(double, double)> coords) => [
        for (final (i, c) in coords.indexed)
          GeoSample(
            lat: c.$1,
            lon: c.$2,
            accuracyM: 8,
            recordedAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: i)),
          ),
      ];

  testWidgets('formes de tracés reconnaissables', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 140));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Un carré, une ligne droite, un zigzag, et un trajet trop court.
    final square = path(const [
      (48.850, 2.290), (48.850, 2.300), (48.860, 2.300),
      (48.860, 2.290), (48.850, 2.290),
    ]);
    final straight = path(const [
      (48.850, 2.290), (48.855, 2.290), (48.860, 2.290),
    ]);
    final zigzag = path(const [
      (48.850, 2.290), (48.853, 2.296), (48.856, 2.290),
      (48.859, 2.296), (48.862, 2.290),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                RouteThumbnail(samples: square, size: 72),
                RouteThumbnail(samples: straight, size: 72),
                RouteThumbnail(samples: zigzag, size: 72),
                // Moins de deux points : icône de repli, pas un tracé vide.
                const RouteThumbnail(samples: [], size: 72),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/thumbnails.png'),
    );
  });
}
