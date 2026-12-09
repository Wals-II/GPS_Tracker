import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

@DataClassName('Trip')
class Trips extends Table {
  IntColumn get id => integer().autoIncrement()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();

  /// Distance figée à la clôture du trajet, pour ne pas recalculer
  /// toute la trace à chaque affichage de la liste.
  RealColumn get distanceM => real().withDefault(const Constant(0))();
}

@DataClassName('TrackPointRow')
class TrackPoints extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get tripId =>
      integer().references(Trips, #id, onDelete: KeyAction.cascade)();
  RealColumn get lat => real()();
  RealColumn get lon => real()();
  RealColumn get accuracyM => real()();
  RealColumn get altitudeM => real().nullable()();
  RealColumn get speedMps => real().nullable()();
  DateTimeColumn get recordedAt => dateTime()();
}

/// Repères posés par l'utilisateur, pour lui seul.
///
/// Jamais partagés, jamais envoyés nulle part — aucun serveur. C'est ce qui les
/// distingue d'un signalement communautaire.
@DataClassName('Marker')
class Markers extends Table {
  IntColumn get id => integer().autoIncrement()();
  RealColumn get lat => real()();
  RealColumn get lon => real()();

  /// Catégorie, stockée par son nom : lisible en base, et un ajout futur
  /// ne décale pas les valeurs existantes comme le ferait un index.
  TextColumn get kind => text()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// Nombre de fois où l'on a confirmé que le repère était toujours là.
  ///
  /// Chaque confirmation repousse la péremption : sans ce compteur, un
  /// chantier vu tous les jours pendant un mois s'effacerait quand même au
  /// bout de sa demi-vie, et il faudrait le reposer.
  IntColumn get confirms => integer().withDefault(const Constant(0))();

  /// Nombre de fois où l'on a constaté qu'il n'y était plus.
  IntColumn get denies => integer().withDefault(const Constant(0))();

  /// Dernier moment où le repère a été confirmé sur place.
  ///
  /// Distinct de [createdAt], qui reste la date de pose : c'est cette date-ci
  /// qui sert à juger la fraîcheur.
  DateTimeColumn get lastSeenAt => dateTime().nullable()();
}

/// Lieux favoris à accès rapide — Domicile, Travail.
///
/// Une entrée par emplacement, identifiée par [slot] ('home' / 'work') :
/// définir son domicile écrase l'ancien plutôt que d'en accumuler. Séparée des
/// repères de danger, qui n'ont rien à voir — un favori ne s'alerte pas, ne se
/// périme pas, ne se partage pas.
class Favourites extends Table {
  /// 'home' ou 'work'. Sert de clé : un seul domicile, un seul travail.
  TextColumn get slot => text()();
  RealColumn get lat => real()();
  RealColumn get lon => real()();

  /// Adresse lisible, telle que la recherche l'a renvoyée.
  TextColumn get name => text().nullable()();

  @override
  Set<Column> get primaryKey => {slot};
}

/// Porte-monnaie du joueur : une seule ligne (id = 0).
///
/// Les points se gagnent par l'usage, les gems s'achètent. Stocké en base pour
/// survivre à un redémarrage — un solde en mémoire se perdrait à la fermeture.
@DataClassName('WalletRow')
class Wallets extends Table {
  IntColumn get id => integer().withDefault(const Constant(0))();
  IntColumn get points => integer().withDefault(const Constant(0))();
  IntColumn get gems => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Skins possédés, par identifiant de catalogue.
@DataClassName('OwnedSkinRow')
class OwnedSkins extends Table {
  TextColumn get skinId => text()();
  DateTimeColumn get acquiredAt => dateTime()();

  @override
  Set<Column> get primaryKey => {skinId};
}

/// Skin équipé par type ('routeColor' / 'lineStyle' / 'vehicle') : une seule
/// entrée par type, le type sert de clé.
@DataClassName('EquippedSkinRow')
class EquippedSkins extends Table {
  TextColumn get kind => text()();
  TextColumn get skinId => text()();

  @override
  Set<Column> get primaryKey => {kind};
}

/// Réglages généraux en clé/valeur (texte). Générique exprès : un nouveau
/// réglage = une nouvelle clé, sans migration de schéma. Sert au profil
/// carburant du véhicule, et à tout réglage futur.
@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(tables: [
  Trips,
  TrackPoints,
  Markers,
  Favourites,
  Wallets,
  OwnedSkins,
  EquippedSkins,
  Settings,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'gps_tracker', web: _webOptions));

  /// Où trouver SQLite dans un navigateur.
  ///
  /// Sans ce paramètre, drift lève « When compiling to the web, the `web`
  /// parameter needs to be set » au premier accès — et l'exception part dans
  /// un `Future` non attendu, donc l'app reste à l'écran sans rien dire :
  /// « Démarrer » ne démarre pas, les repères ne se posent pas.
  ///
  /// Les deux fichiers sont livrés dans `web/`, donc servis à la racine à
  /// côté de `main.dart.js`. Les URI sont relatives exprès : une URL absolue
  /// casserait dès que l'app est servie sous un sous-chemin.
  ///
  /// Ignoré sur Android, iOS et desktop, qui passent par `native`.
  static final _webOptions = DriftWebOptions(
    sqlite3Wasm: Uri.parse('sqlite3.wasm'),
    driftWorker: Uri.parse('drift_worker.js'),
  );

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onUpgrade: (m, from, to) async {
          // v1 -> v2 : ajout des repères personnels. Les trajets existants
          // doivent survivre à la mise à jour, sinon l'utilisateur perd son
          // historique en installant une version.
          if (from < 2) await m.createTable(markers);
          // v2 -> v3 : confirmer ou infirmer un repère. Ajout de colonnes
          // plutôt que recréation de la table : les repères déjà posés ne
          // doivent pas disparaître dans la mise à jour.
          //
          // **`from == 2`, surtout pas `from < 3`.** Un appareil en v1 vient
          // de créer la table markers via `createTable` juste au-dessus — et
          // `createTable` la crée avec le schéma **courant**, colonnes
          // `confirms`/`denies`/`last_seen_at` comprises. Rejouer `addColumn`
          // dessus levait « duplicate column name: confirms », faisait
          // échouer la migration, et rendait la base inutilisable. Seul un
          // appareil réellement en v2 a la table sans ces colonnes.
          if (from == 2) {
            await m.addColumn(markers, markers.confirms);
            await m.addColumn(markers, markers.denies);
            await m.addColumn(markers, markers.lastSeenAt);
          }
          // v3 -> v4 : favoris Domicile/Travail. Nouvelle table, sans toucher
          // aux trajets ni aux repères existants.
          if (from < 4) await m.createTable(favourites);
          // v4 -> v5 : économie (points/gems + skins). Trois tables neuves ;
          // les trajets, repères et favoris existants ne bougent pas. Le
          // contenu par défaut (porte-monnaie à zéro, skins d'origine possédés
          // et équipés) est semé à l'ouverture par le dépôt, pas ici.
          if (from < 5) {
            await m.createTable(wallets);
            await m.createTable(ownedSkins);
            await m.createTable(equippedSkins);
          }
          // v5 -> v6 : réglages clé/valeur (profil carburant, etc.).
          if (from < 6) await m.createTable(settings);
        },
        beforeOpen: (details) async {
          // Sans ça, ON DELETE CASCADE est silencieusement ignoré par SQLite.
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}
