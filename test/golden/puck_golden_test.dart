import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/app.dart';
import 'package:gps_tracker/features/map/location_puck.dart';

/// Rend le marqueur de position dans ses états, sur fond de carte simulé.
///
/// Le cône de direction est du dessin sur canvas : aucun test de widget ne
/// dit s'il pointe au bon endroit. Seule l'image le montre.
void main() {
  Widget host(List<Widget> pucks) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          // Gris moyen : un cône translucide invisible sur blanc serait un
          // faux positif.
          backgroundColor: const Color(0xFFBFC8C4),
          body: Center(
            child: Wrap(spacing: 24, runSpacing: 24, children: pucks),
          ),
        ),
      );

  testWidgets('puck directionnel aux quatre points cardinaux', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      host(const [
        LocationPuck(headingDeg: 0, headingAccuracyDeg: 20),
        LocationPuck(headingDeg: 90, headingAccuracyDeg: 20),
        LocationPuck(headingDeg: 180, headingAccuracyDeg: 20),
        LocationPuck(headingDeg: 270, headingAccuracyDeg: 20),
      ]),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/puck_cardinal.png'),
    );
  });

  testWidgets('cap incertain, cap précis, et cap inconnu', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      host(const [
        // Cône large : cap peu fiable.
        LocationPuck(headingDeg: 45, headingAccuracyDeg: 60),
        // Cône étroit : cap fiable.
        LocationPuck(headingDeg: 45, headingAccuracyDeg: 10),
        // Aucun cap : point seul, pas de cône inventé.
        LocationPuck(),
      ]),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/puck_accuracy.png'),
    );
  });
}
