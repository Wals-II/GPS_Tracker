import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/economy.dart';
import '../../core/marker_kind.dart';
import '../../core/marker_proximity.dart';
import '../../core/sound_mode.dart';
import '../../data/marker_repository.dart';
import '../../providers.dart';
import '../map/map_controller.dart';
import '../skins/economy_controller.dart';

/// Dernière alerte de proximité, à afficher.
class MarkerAlert {
  const MarkerAlert(
    this.kind,
    this.distanceM,
    this.note, {
    required this.markerId,
    this.zonePercent = 0,
  });

  final MarkerKind kind;
  final double distanceM;
  final String? note;

  /// Repère concerné, pour pouvoir le confirmer ou l'infirmer. Sans lui, la
  /// carte d'alerte ne pourrait qu'informer, jamais apprendre.
  final int markerId;

  /// Avancée dans l'approche, de 0 à 100. Remplit la jauge de la carte.
  final double zonePercent;

  String get spoken => note == null || note!.isEmpty
      ? 'Attention, ${kind.label.toLowerCase()}.'
      : 'Attention, ${kind.label.toLowerCase()} : $note.';
}

/// Surveille l'approche des repères personnels et déclenche l'alerte.
class MarkerAlertController extends Notifier<MarkerAlert?> {
  final _watcher = ProximityWatcher();

  @override
  MarkerAlert? build() {
    ref.listen(trackingProvider, (_, next) {
      final position = next.last;
      if (position == null) return;
      if (!ref.read(markerAlertsEnabledProvider)) return;

      final markers = ref.read(markersProvider).valueOrNull;
      if (markers == null || markers.isEmpty) return;

      final approaches = _watcher.check(
        position,
        markers.map(MarkerRepository.toProximity).toList(),
      );
      if (approaches.isEmpty) return;

      // Un seul repère annoncé à la fois : deux voix qui se chevauchent
      // n'apprennent rien au conducteur.
      //
      // On privilégie une approche qui parle. Entrer dans la zone d'un
      // repère et sortir de celle d'un autre au même instant arrive en
      // ville ; c'est l'entrée qui compte, la sortie n'est qu'une fin.
      final closest = approaches.firstWhere(
        (a) => a.speaks,
        orElse: () => approaches.first,
      );
      // On vient de dépasser le repère : on n'actualise plus la distance et on
      // ne parle plus, mais on NE l'efface PAS tout de suite. La carte reste le
      // temps du minuteur déjà armé — quelques secondes après le passage —
      // pour laisser le temps de répondre « toujours là / plus là ». Sans ce
      // délai, elle disparaissait à l'instant précis où l'on passait, souvent
      // avant même qu'on ait pu répondre.
      if (closest.zone == ZoneState.left) {
        // Garde-fou : si aucun minuteur ne court (cas limite), en armer un.
        _dismissTimer ??= Timer(
          Duration(seconds: MarkerKind.fromId(closest.marker.kindId).timeoutSeconds),
          () {
            if (state?.markerId == closest.marker.id) state = null;
          },
        );
        return;
      }

      final source = markers.firstWhere((m) => m.id == closest.marker.id);
      final alert = MarkerAlert(
        MarkerKind.fromId(source.kind),
        closest.distanceM,
        source.note,
        markerId: source.id,
        zonePercent: closest.zonePercent,
      );

      // Seule la première entrée sonne. Les fixes suivants ne font que
      // rafraîchir la distance affichée, en silence. Selon le mode sonore :
      // voix → phrase complète ; bip → simple bip d'approche ; muet → rien.
      final mode = ref.read(soundModeProvider);
      if (closest.speaks && mode == SoundMode.chime) {
        unawaited(ref.read(voiceServiceProvider).chime());
      }
      if (closest.speaks && ref.read(voiceEnabledProvider)) {
        developer.log(
          'repère à ${closest.distanceM.round()} m : ${alert.kind.label}',
          name: 'gps',
        );
        unawaited(ref.read(voiceServiceProvider).speak(alert.spoken));
      }

      state = alert;

      // Le compte à rebours de la distance garde la carte vivante : on
      // réarme le délai d'effacement à chaque mise à jour, si bien que la
      // carte reste tant qu'on approche et disparaît quelques secondes après
      // la dernière — repère dépassé, ou position perdue.
      _dismissTimer?.cancel();
      _dismissTimer = Timer(
        Duration(seconds: alert.kind.timeoutSeconds),
        () {
          if (state?.markerId == alert.markerId) state = null;
        },
      );
    });

    ref.onDispose(() => _dismissTimer?.cancel());
    return null;
  }

  Timer? _dismissTimer;

  /// « Toujours là. » Repousse la péremption du repère et ferme la carte.
  Future<void> confirm() async {
    final alert = state;
    if (alert == null) return;
    _watcher.silence(alert.markerId);
    _dismissTimer?.cancel();
    state = null;
    // Répondre rapporte des points — le MÊME nombre qu'on dise « oui » ou
    // « non » : on récompense la participation, pas la réponse, pour ne pas
    // pousser à mentir.
    unawaited(ref.read(economyProvider.notifier).earn(EarnRules.alertAnswer));
    await ref.read(markerRepositoryProvider).confirm(alert.markerId);
  }

  /// « Plus là. » Deux démentis de plus que de confirmations l'effacent.
  ///
  /// Ne rien répondre n'est pas un démenti : ignorer une carte en conduisant
  /// est le cas le plus fréquent, et le compter contre le repère supprimerait
  /// des signalements parfaitement valables.
  Future<void> deny() async {
    final alert = state;
    if (alert == null) return;
    _watcher.silence(alert.markerId);
    _dismissTimer?.cancel();
    state = null;
    // Même gain que « toujours là » : la réponse ne change pas la récompense.
    unawaited(ref.read(economyProvider.notifier).earn(EarnRules.alertAnswer));
    await ref.read(markerRepositoryProvider).deny(alert.markerId);
  }

  void dismiss() {
    final alert = state;
    if (alert != null) _watcher.silence(alert.markerId);
    _dismissTimer?.cancel();
    state = null;
  }
}

final markerAlertProvider =
    NotifierProvider<MarkerAlertController, MarkerAlert?>(
  MarkerAlertController.new,
);
