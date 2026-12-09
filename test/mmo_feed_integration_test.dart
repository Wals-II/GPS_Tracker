// Preuve A→Z du cycle de vie complet du flux communautaire, sur une VRAIE base
// (SQLite en mémoire) via MarkerRepository.syncCommunity — sans réseau.
//
//   flutter test test/mmo_feed_integration_test.dart
//
// Couvre : première ouverture (tout apparaît), confirmation (reste vivant),
// disparition propagée (supprimé quand absent du flux), et préservation des
// repères personnels (jamais touchés par le flux).
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/marker_kind.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/data/marker_repository.dart';
import 'package:gps_tracker/routing/mmo_source.dart';

CommunityMarker intent(String uuid, MarkerKind kind, {DateTime? at}) =>
    CommunityMarker(
      uuid: uuid,
      kind: kind,
      lat: 48.85,
      lon: 2.35,
      reportedAt: at ?? DateTime(2026, 1, 1, 12),
    );

void main() {
  late AppDatabase db;
  late MarkerRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = MarkerRepository(db);
  });
  tearDown(() => db.close());

  test('première ouverture : toutes les alertes présentes apparaissent', () async {
    // Simule l'ouverture de l'app après que des alertes existent déjà.
    final r = await repo.syncCommunity([
      intent('a', MarkerKind.police),
      intent('b', MarkerKind.accident),
      intent('c', MarkerKind.animals),
    ]);
    expect(r.ajoutes, 3);

    final all = await repo.all();
    expect(all.length, 3);
    // La date affichée est bien celle du signalement, pas celle de l'ouverture.
    expect(all.every((m) => m.createdAt == DateTime(2026, 1, 1, 12)), isTrue);
    // Toutes marquées comme venant du flux.
    expect(all.every((m) => externalUuidOf(m.note) != null), isTrue);
  });

  test('confirmation : une alerte toujours présente reste vivante, sans doublon',
      () async {
    await repo.syncCommunity([intent('a', MarkerKind.police)]);
    final r = await repo.syncCommunity([intent('a', MarkerKind.police)]);

    expect(r.ajoutes, 0);
    expect(r.confirmes, 1);
    final all = await repo.all();
    expect(all.length, 1); // pas de doublon
    expect(all.single.confirms, 1); // fraîcheur repoussée
  });

  test('disparition propagée : absente du flux → supprimée ici', () async {
    await repo.syncCommunity([
      intent('a', MarkerKind.police),
      intent('b', MarkerKind.accident),
    ]);

    // 'a' a disparu côté serveur ; seule 'b' est renvoyée.
    final r = await repo.syncCommunity([intent('b', MarkerKind.accident)]);
    expect(r.supprimes, 1);

    final all = await repo.all();
    expect(all.length, 1);
    expect(externalUuidOf(all.single.note), 'b');
  });

  test('les repères personnels ne sont JAMAIS touchés par le flux', () async {
    // L'utilisateur pose un repère à lui.
    await repo.add(lat: 48.9, lon: 2.4, kind: MarkerKind.police, note: 'Chez moi');
    // Le flux arrive, puis se vide entièrement.
    await repo.syncCommunity([intent('a', MarkerKind.police)]);
    final r = await repo.syncCommunity([]); // plus rien côté flux

    expect(r.supprimes, 1); // seul le repère du flux part
    final all = await repo.all();
    expect(all.length, 1);
    expect(all.single.note, 'Chez moi'); // le perso survit
  });

  test('flux vide au premier appel : rien ne casse', () async {
    final r = await repo.syncCommunity([]);
    expect(r, (ajoutes: 0, confirmes: 0, supprimes: 0));
    expect(await repo.all(), isEmpty);
  });
}
