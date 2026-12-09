import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/data/favourite_repository.dart';

void main() {
  late AppDatabase db;
  late FavouriteRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = FavouriteRepository(db);
  });
  tearDown(() => db.close());

  test('définir puis relire un favori', () async {
    await repo.set(FavouriteSlot.home, lat: 48.85, lon: 2.29, name: 'Chez moi');
    final home = await repo.get(FavouriteSlot.home);
    expect(home?.lat, 48.85);
    expect(home?.name, 'Chez moi');
    // Le travail, lui, reste vide.
    expect(await repo.get(FavouriteSlot.work), isNull);
  });

  test('redéfinir un favori remplace, n empile pas', () async {
    await repo.set(FavouriteSlot.home, lat: 1, lon: 1, name: 'Ancien');
    await repo.set(FavouriteSlot.home, lat: 2, lon: 2, name: 'Nouveau');
    final all = await repo.watchAll().first;
    expect(all.where((f) => f.slot == 'home'), hasLength(1));
    expect((await repo.get(FavouriteSlot.home))?.name, 'Nouveau');
  });

  test('domicile et travail coexistent', () async {
    await repo.set(FavouriteSlot.home, lat: 1, lon: 1);
    await repo.set(FavouriteSlot.work, lat: 3, lon: 3, name: 'Bureau');
    final all = await repo.watchAll().first;
    expect(all, hasLength(2));
  });

  test('supprimer un favori', () async {
    await repo.set(FavouriteSlot.work, lat: 3, lon: 3);
    await repo.remove(FavouriteSlot.work);
    expect(await repo.get(FavouriteSlot.work), isNull);
  });
}
