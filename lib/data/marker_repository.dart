import 'package:drift/drift.dart';

import '../core/marker_kind.dart';
import '../core/marker_confidence.dart';
import '../core/marker_proximity.dart';
import '../routing/mmo_source.dart';
import 'database.dart';

/// Accès aux repères personnels.
///
/// Séparé de [TripRepository] : les repères n'ont aucun lien avec les
/// trajets, et les mélanger ferait grossir une classe déjà centrale.
class MarkerRepository {
  MarkerRepository(this._db);

  final AppDatabase _db;

  Future<int> add({
    required double lat,
    required double lon,
    required MarkerKind kind,
    String? note,
    DateTime? at,
  }) =>
      _db.into(_db.markers).insert(
            MarkersCompanion.insert(
              lat: lat,
              lon: lon,
              kind: kind.id,
              note: Value(note),
              createdAt: at ?? DateTime.now(),
            ),
          );

  Stream<List<Marker>> watchAll() {
    final q = _db.select(_db.markers)
      ..orderBy([(m) => OrderingTerm.desc(m.createdAt)]);
    return q.watch();
  }

  Future<List<Marker>> all() async {
    final q = _db.select(_db.markers)
      ..orderBy([(m) => OrderingTerm.desc(m.createdAt)]);
    return q.get();
  }

  Future<void> delete(int id) =>
      (_db.delete(_db.markers)..where((m) => m.id.equals(id))).go();

  Future<void> deleteAll() => _db.delete(_db.markers).go();

  /// « Toujours là. » Repousse la péremption.
  ///
  /// C'est la date de confirmation, et non celle de pose, qui compte ensuite
  /// pour juger la fraîcheur : un chantier revu chaque jour ne doit pas
  /// s'effacer au bout de sa demi-vie et obliger à le reposer.
  Future<void> confirm(int id, {DateTime? at}) => _db.customUpdate(
        'UPDATE markers SET confirms = confirms + 1, last_seen_at = ? '
        'WHERE id = ?',
        variables: [
          Variable.withInt((at ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000),
          Variable.withInt(id),
        ],
        // `customUpdate` avec `updates` réveille les stream queries ;
        // `customStatement`, lui, ne notifie personne. Sans cela, la liste
        // « Mes repères » restait figée après un « Toujours là » — le
        // compteur de confiance ne bougeait pas à l'écran.
        updates: {_db.markers},
      );

  /// « Plus là. » Deux démentis de plus que de confirmations effacent le
  /// repère.
  ///
  /// Seuil bas parce qu'il n'y a qu'un utilisateur : attendre une foule qui
  /// n'existe pas laisserait des signalements morts pour toujours. Deux
  /// plutôt qu'un, pour qu'une erreur de doigt en conduisant ne suffise pas.
  Future<bool> deny(int id) async {
    await _db.customUpdate(
      'UPDATE markers SET denies = denies + 1 WHERE id = ?',
      variables: [Variable.withInt(id)],
      updates: {_db.markers},
    );
    final row = await (_db.select(_db.markers)..where((m) => m.id.equals(id)))
        .getSingleOrNull();
    if (row == null) return false;
    if (row.denies - row.confirms < 2) return false;
    await delete(id);
    return true;
  }

  /// Repères encore assez frais pour alerter — donc les seuls à montrer sur
  /// la carte.
  ///
  /// La carte affichait tout ce qui était en base, alerte ou pas : une
  /// patrouille vue il y a deux heures restait dessinée alors que la couche
  /// d'approche la taisait déjà, sa confiance étant tombée sous le plancher.
  /// On voyait donc un repère sur lequel on passait sans que rien ne parle —
  /// exactement la contradiction signalée. Montrer précisément ce qui peut
  /// encore alerter la lève : **visible équivaut à annonçable**.
  ///
  /// Un « toujours là » repousse `last_seen_at`, donc [freshnessDate], donc la
  /// confiance : le repère réapparaît et réalerte. C'est ce qui permettra plus
  /// tard à un flux externe (repères de trafic) de le maintenir en vie sans
  /// rien changer ici.
  static List<Marker> alertableMarkers(List<Marker> all, DateTime now) => [
        for (final m in all)
          if (worthAlerting(MarkerKind.fromId(m.kind), freshnessDate(m), now))
            m,
      ];

  /// Date qui fait foi pour la fraîcheur : la dernière confirmation si elle
  /// existe, sinon la pose.
  static DateTime freshnessDate(Marker m) => m.lastSeenAt ?? m.createdAt;

  /// Efface les signalements devenus trop vieux pour signifier quoi que ce
  /// soit.
  ///
  /// `MarkerKind.halfLife` promettait cette péremption depuis le début sans
  /// que rien ne l'applique : une patrouille signalée la semaine dernière
  /// restait en base pour toujours, invisible dans les alertes mais bien
  /// présente dans la liste, à faire douter de tout le reste.
  ///
  /// Ne touche jamais aux catégories permanentes — une sortie d'école ne se
  /// périme pas — ni aux repères que l'utilisateur a posés pour lui seul.
  ///
  /// [now] est injectable pour que la règle se teste sans attendre.
  Future<int> pruneStale({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final all = await _db.select(_db.markers).get();

    final doomed = [
      for (final m in all)
        if (MarkerKind.fromId(m.kind).shareable &&
            isStale(MarkerKind.fromId(m.kind), freshnessDate(m), at))
          m.id,
    ];
    if (doomed.isEmpty) return 0;

    await (_db.delete(_db.markers)..where((m) => m.id.isIn(doomed))).go();
    return doomed.length;
  }

  /// Réconcilie les repères du flux communautaire avec la base — c'est le flux
  /// externe que [alertableMarkers] anticipait déjà.
  ///
  /// Trois effets, en une passe :
  ///   - un repère communautaire nouveau est inséré, avec sa vraie date de signalement ;
  ///   - un repère communautaire déjà présent est **confirmé**, ce qui repousse
  ///     sa fraîcheur : il reste vivant tant que le flux le renvoie ;
  ///   - un repère communautaire qui a disparu du flux est **supprimé** — la disparition
  ///     là-bas se propage ici, comme demandé.
  ///
  /// Ne touche JAMAIS aux repères posés par l'utilisateur : eux n'ont pas de
  /// note `mmo:`. Un flux externe ne doit pas pouvoir effacer un repère perso.
  Future<({int ajoutes, int confirmes, int supprimes})> syncCommunity(
    List<CommunityMarker> incoming, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();

    // Ce qui est déjà en base et vient du flux : note commençant par `mmo:`.
    final existants = await (_db.select(_db.markers)
          ..where((m) => m.note.like('$notePrefix%')))
        .get();
    final parUuid = {
      for (final m in existants)
        if (externalUuidOf(m.note) case final u?) u: m,
    };

    final vus = <String>{};
    var ajoutes = 0, confirmes = 0;

    for (final it in incoming) {
      vus.add(it.uuid);
      final deja = parUuid[it.uuid];
      if (deja == null) {
        await _db.into(_db.markers).insert(
              MarkersCompanion.insert(
                lat: it.lat,
                lon: it.lon,
                kind: it.kind.id,
                note: Value<String?>(it.externalKey),
                createdAt: it.reportedAt,
                lastSeenAt: Value<DateTime?>(at),
              ),
            );
        ajoutes++;
      } else {
        await confirm(deja.id, at: at);
        confirmes++;
      }
    }

    // Disparus du flux → supprimés. Seulement les repères du flux, jamais ceux
    // de l'utilisateur.
    final aSupprimer = [
      for (final m in existants)
        if (externalUuidOf(m.note) case final u? when !vus.contains(u)) m.id,
    ];
    if (aSupprimer.isNotEmpty) {
      await (_db.delete(_db.markers)..where((m) => m.id.isIn(aSupprimer))).go();
    }

    return (ajoutes: ajoutes, confirmes: confirmes, supprimes: aSupprimer.length);
  }

  /// Convertit pour la couche pure de détection d'approche.
  static ProximityMarker toProximity(Marker m) => ProximityMarker(
        id: m.id,
        lat: m.lat,
        lon: m.lon,
        kindId: m.kind,
        // La date de pose sert à taire les signalements périmés : sans elle,
        // une patrouille vue il y a trois heures alerterait encore.
        createdAt: freshnessDate(m),
      );
}
