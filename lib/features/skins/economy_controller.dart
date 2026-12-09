import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/economy.dart';
import '../../data/database.dart';
import '../../providers.dart';

/// Accès base à l'économie : porte-monnaie, skins possédés, skins équipés.
///
/// Sème le contenu par défaut à la première ouverture (porte-monnaie à zéro,
/// skin d'origine de chaque type possédé ET équipé) pour qu'il y ait toujours
/// quelque chose d'équipé — sinon le rendu n'aurait aucune couleur à poser.
class EconomyRepository {
  EconomyRepository(this._db);

  final AppDatabase _db;

  /// Solde de points injecté en DÉVELOPPEMENT, pour tester les achats sans
  /// avoir à gagner des points. À passer à 0 (ou retirer le top-up ci-dessous)
  /// avant publication.
  static const int kDevSeedPoints = 9999999;

  Future<void> ensureSeeded() async {
    final w = await _db.select(_db.wallets).getSingleOrNull();
    if (w == null) {
      await _db.into(_db.wallets).insert(
            const WalletsCompanion(
                id: Value(0), points: Value(kDevSeedPoints), gems: Value(0)),
          );
    } else if (w.points < kDevSeedPoints) {
      // Recharge auto en dev : on reste approvisionné d'un lancement à l'autre.
      await _db.into(_db.wallets).insertOnConflictUpdate(
            const WalletsCompanion(id: Value(0), points: Value(kDevSeedPoints)),
          );
    }
    final owned = await ownedIds();
    final equipped = await equippedMap();
    for (final kind in SkinKind.values) {
      final def = defaultSkinOf(kind);
      if (!owned.contains(def.id)) {
        await _db.into(_db.ownedSkins).insert(
              OwnedSkinsCompanion(
                skinId: Value(def.id),
                acquiredAt: Value(DateTime.now()),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
      if (!equipped.containsKey(kind)) {
        await _db.into(_db.equippedSkins).insert(
              EquippedSkinsCompanion(
                kind: Value(kind.name),
                skinId: Value(def.id),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    }
  }

  Future<Wallet> wallet() async {
    final row = await _db.select(_db.wallets).getSingleOrNull();
    return Wallet(points: row?.points ?? 0, gems: row?.gems ?? 0);
  }

  Future<void> saveWallet(Wallet w) =>
      _db.into(_db.wallets).insertOnConflictUpdate(
            WalletsCompanion(
              id: const Value(0),
              points: Value(w.points),
              gems: Value(w.gems),
            ),
          );

  Future<Set<String>> ownedIds() async {
    final rows = await _db.select(_db.ownedSkins).get();
    return {for (final r in rows) r.skinId};
  }

  Future<void> addOwned(String id) => _db.into(_db.ownedSkins).insert(
        OwnedSkinsCompanion(skinId: Value(id), acquiredAt: Value(DateTime.now())),
        mode: InsertMode.insertOrIgnore,
      );

  Future<Map<SkinKind, String>> equippedMap() async {
    final rows = await _db.select(_db.equippedSkins).get();
    final out = <SkinKind, String>{};
    for (final r in rows) {
      for (final k in SkinKind.values) {
        if (k.name == r.kind) out[k] = r.skinId;
      }
    }
    return out;
  }

  Future<void> equip(SkinKind kind, String id) =>
      _db.into(_db.equippedSkins).insertOnConflictUpdate(
            EquippedSkinsCompanion(kind: Value(kind.name), skinId: Value(id)),
          );

  /// Pays du drapeau choisi pour l'accessoire « drapeau » (code ISO à deux
  /// lettres). Rangé dans la même table que les skins équipés, sous une clé
  /// dédiée hors énum — ce n'est pas un skin du catalogue mais un choix libre.
  static const _flagKey = 'flagCountry';

  Future<String> flagCountry() async {
    final row = await (_db.select(_db.equippedSkins)
          ..where((t) => t.kind.equals(_flagKey)))
        .getSingleOrNull();
    return row?.skinId ?? 'FR';
  }

  Future<void> setFlagCountry(String code) =>
      _db.into(_db.equippedSkins).insertOnConflictUpdate(
            EquippedSkinsCompanion(kind: const Value(_flagKey), skinId: Value(code)),
          );
}

/// État complet de l'économie, lu par l'UI et par le rendu.
class EconomyState {
  const EconomyState({
    required this.wallet,
    required this.owned,
    required this.equipped,
    this.flagCountry = 'FR',
  });

  final Wallet wallet;
  final Set<String> owned;
  final Map<SkinKind, String> equipped;

  /// Code pays (ISO deux lettres) du drapeau choisi pour l'accessoire drapeau.
  final String flagCountry;

  /// Skin actuellement équipé pour un type, ou l'origine à défaut.
  Skin equippedSkin(SkinKind kind) =>
      skinById(equipped[kind] ?? '') ?? defaultSkinOf(kind);

  bool isOwned(String skinId) => owned.contains(skinId);

  EconomyState copyWith({
    Wallet? wallet,
    Set<String>? owned,
    Map<SkinKind, String>? equipped,
    String? flagCountry,
  }) =>
      EconomyState(
        wallet: wallet ?? this.wallet,
        owned: owned ?? this.owned,
        equipped: equipped ?? this.equipped,
        flagCountry: flagCountry ?? this.flagCountry,
      );
}

final economyRepositoryProvider = Provider<EconomyRepository>(
  (ref) => EconomyRepository(ref.watch(databaseProvider)),
);

/// Pilote le porte-monnaie et les skins. Chaque mutation écrit en base puis
/// met l'état à jour, pour que l'UI et le rendu suivent sans relire la base.
class EconomyController extends AsyncNotifier<EconomyState> {
  EconomyRepository get _repo => ref.read(economyRepositoryProvider);

  @override
  Future<EconomyState> build() async {
    await _repo.ensureSeeded();
    return EconomyState(
      wallet: await _repo.wallet(),
      owned: await _repo.ownedIds(),
      equipped: await _repo.equippedMap(),
      flagCountry: await _repo.flagCountry(),
    );
  }

  /// Choisit le pays du drapeau (accessoire drapeau). Code ISO deux lettres.
  Future<void> setFlagCountry(String code) async {
    final s = state.valueOrNull;
    if (s == null) return;
    await _repo.setFlagCountry(code);
    state = AsyncData(s.copyWith(flagCountry: code));
  }

  /// Crédite des points gagnés par l'usage. Un gain nul ou négatif est ignoré.
  Future<void> earn(int points) async {
    final s = state.valueOrNull;
    if (s == null || points <= 0) return;
    final w = s.wallet.earnPoints(points);
    await _repo.saveWallet(w);
    state = AsyncData(s.copyWith(wallet: w));
  }

  /// Crédite des gems (achat intégré validé). Séparé de [earn] : les gems ne se
  /// gagnent jamais par l'usage.
  Future<void> creditGems(int gems) async {
    final s = state.valueOrNull;
    if (s == null || gems <= 0) return;
    final w = s.wallet.addGems(gems);
    await _repo.saveWallet(w);
    state = AsyncData(s.copyWith(wallet: w));
  }

  /// Achète un skin. Rend `false` si le solde est insuffisant — l'appelant
  /// garde la main sur le message, on ne passe jamais en négatif.
  Future<bool> buyWithPoints(Skin skin) async {
    final s = state.valueOrNull;
    if (s == null) return false;
    if (s.isOwned(skin.id)) return true;
    final w = s.wallet.spendPoints(skin);
    if (w == null) return false; // pas proposé en points, ou solde insuffisant
    await _repo.saveWallet(w);
    await _repo.addOwned(skin.id);
    state = AsyncData(s.copyWith(wallet: w, owned: {...s.owned, skin.id}));
    return true;
  }

  /// Accorde un skin sans débiter de monnaie : appelé après un achat store
  /// validé OU une restauration d'achats. C'est ce qui rend les premiums
  /// durables sans base — le store fait foi de la possession.
  Future<void> grantOwned(String skinId) async {
    final s = state.valueOrNull;
    if (s == null || s.isOwned(skinId)) return;
    await _repo.addOwned(skinId);
    state = AsyncData(s.copyWith(owned: {...s.owned, skinId}));
  }

  /// Équipe un skin déjà possédé. Ignore un skin non possédé.
  Future<void> equip(Skin skin) async {
    final s = state.valueOrNull;
    if (s == null || !s.isOwned(skin.id)) return;
    await _repo.equip(skin.kind, skin.id);
    state = AsyncData(
      s.copyWith(equipped: {...s.equipped, skin.kind: skin.id}),
    );
  }
}

final economyProvider =
    AsyncNotifierProvider<EconomyController, EconomyState>(EconomyController.new);

/// Payload du skin équipé pour un type (couleur, style, véhicule), avec repli
/// sur l'origine tant que l'état charge. Exposé à part pour que le rendu s'y
/// abonne sans manipuler tout l'état.
String equippedPayload(WidgetRef ref, SkinKind kind) {
  final s = ref.watch(economyProvider).valueOrNull;
  return (s?.equippedSkin(kind) ?? defaultSkinOf(kind)).payload;
}
