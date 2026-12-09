import 'package:drift/drift.dart';

import 'database.dart';

/// Emplacements favoris connus. Deux suffisent aux trajets du quotidien ;
/// c'est ce que proposent Waze et Google, et pas un de plus par défaut.
enum FavouriteSlot {
  home('home', 'Domicile'),
  work('work', 'Travail');

  const FavouriteSlot(this.id, this.label);

  /// Identifiant stocké en base (clé de la ligne).
  final String id;

  /// Nom affiché.
  final String label;
}

/// Lecture et écriture des favoris.
///
/// Un favori par [FavouriteSlot] : redéfinir son domicile **remplace**
/// l'ancien au lieu d'en empiler, d'où l'`insertOnConflictUpdate` sur la clé
/// `slot`.
class FavouriteRepository {
  FavouriteRepository(this._db);

  final AppDatabase _db;

  Stream<List<Favourite>> watchAll() => _db.select(_db.favourites).watch();

  Future<Favourite?> get(FavouriteSlot slot) =>
      (_db.select(_db.favourites)..where((f) => f.slot.equals(slot.id)))
          .getSingleOrNull();

  Future<void> set(
    FavouriteSlot slot, {
    required double lat,
    required double lon,
    String? name,
  }) =>
      _db.into(_db.favourites).insertOnConflictUpdate(
            FavouritesCompanion.insert(
              slot: slot.id,
              lat: lat,
              lon: lon,
              name: Value(name),
            ),
          );

  Future<void> remove(FavouriteSlot slot) =>
      (_db.delete(_db.favourites)..where((f) => f.slot.equals(slot.id))).go();
}
