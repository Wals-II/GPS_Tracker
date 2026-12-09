import 'package:drift/drift.dart';

import 'database.dart';

/// Lecture/écriture des réglages clé/valeur.
class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  Future<String?> get(String key) async {
    final row = await (_db.select(_db.settings)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> set(String key, String value) =>
      _db.into(_db.settings).insertOnConflictUpdate(
            SettingsCompanion(key: Value(key), value: Value(value)),
          );
}
