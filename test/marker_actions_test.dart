import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/features/markers/marker_actions.dart';
import 'package:gps_tracker/providers.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  testWidgets('la feuille montre le type, l heure de mise à jour et une croix',
      (tester) async {
    final marker = Marker(
      id: 1,
      lat: 48.85,
      lon: 2.29,
      kind: 'police',
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
      confirms: 0,
      denies: 0,
      // Reconfirmé il y a 20 min : c'est cette date qui doit s'afficher.
      lastSeenAt: DateTime.now().subtract(const Duration(minutes: 20)),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showMarkerActions(context, marker),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();

    // Type précis.
    expect(find.text('Police'), findsOneWidget);
    // Heure de mise à jour (dernière confirmation).
    expect(find.textContaining('Mis à jour'), findsOneWidget);
    expect(find.textContaining('20 min'), findsOneWidget);
    // Croix de fermeture.
    expect(find.byIcon(Icons.close), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Police'), findsNothing);
  });
}
