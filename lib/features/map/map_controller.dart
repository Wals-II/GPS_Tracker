import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/geo_sample.dart';
import '../../core/jump_filter.dart';
import '../../core/location_state.dart';
import '../../core/trip_stats.dart';
import '../../providers.dart';

class TrackingState {
  const TrackingState({
    this.status = LocationStatus.notOptedIn,
    this.last,
    this.track = const [],
    this.activeTripId,
    this.stats = TripStats.empty,
  });

  final LocationStatus status;
  final GeoSample? last;

  /// Points du trajet en cours. Vide si on ne fait qu'observer sa position.
  ///
  /// Vue en lecture seule sur la liste du contrôleur : elle n'est jamais
  /// recopiée, sinon l'accumulation est quadratique sur un long trajet.
  final List<GeoSample> track;
  final int? activeTripId;

  /// Statistiques tenues à jour de façon incrémentale.
  ///
  /// C'était un getter appelant `computeStats` sur toute la trace : l'écran
  /// le lisant à chaque frame, un trajet de 3 h coûtait des dizaines de
  /// millions de haversine pour un résultat identique.
  final TripStats stats;

  bool get isRecording => activeTripId != null;

  TrackingState copyWith({
    LocationStatus? status,
    GeoSample? last,
    List<GeoSample>? track,
    int? activeTripId,
    TripStats? stats,
    bool clearTrip = false,
    bool clearLast = false,
  }) =>
      TrackingState(
        status: status ?? this.status,
        last: clearLast ? null : (last ?? this.last),
        track: track ?? this.track,
        activeTripId: clearTrip ? null : (activeTripId ?? this.activeTripId),
        stats: stats ?? this.stats,
      );
}

class TrackingController extends Notifier<TrackingState> {
  StreamSubscription<GeoSample>? _sub;

  /// Liste mutée en place, exposée en lecture seule dans l'état.
  final List<GeoSample> _track = [];
  final TripStatsAccumulator _acc = TripStatsAccumulator();

  late final List<GeoSample> _trackView = UnmodifiableListView(_track);

  void _resetTrack() {
    _track.clear();
    _acc.reset();
  }

  @override
  TrackingState build() {
    ref.onDispose(() => _sub?.cancel());
    // Changer de source (démo <-> GPS réel) relance l'écoute.
    ref.listen(locationServiceProvider, (_, __) {
      if (_sub == null) return;
      // Sans cet oubli, la dernière position fictive restait affichée après
      // la coupure du mode démo — sans bandeau, donc présentée comme vraie.
      unawaited(_switchSource());
    });
    return const TrackingState();
  }

  /// Opt-in explicite : demande la permission puis commence à afficher la
  /// position. N'enregistre rien tant qu'un trajet n'est pas démarré.
  Future<void> enableLocation() async {
    // En mode démo la source est factice : aucune permission à demander,
    // et geolocator n'est pas disponible sur toutes les plateformes.
    if (ref.read(demoModeProvider)) {
      _trace('mode démo : permission contournée');
      state = state.copyWith(status: LocationStatus.ready);
      _listen();
      return;
    }

    final status = await ref.read(permissionFlowProvider).request();
    _trace('permission -> ${status.name}');
    state = state.copyWith(status: status);
    if (status == LocationStatus.ready) _listen();
  }

  void _listen({bool background = false}) {
    _sub?.cancel();
    _sub = ref.read(locationServiceProvider).watch(background: background).listen(
      _onSample,
      onError: (Object e) async {
        _trace('flux de position en erreur : $e');
        // Sans ça, un trajet en cours reste ouvert pour toujours : il
        // disparaît de l'historique (filtré sur endedAt) sans être effaçable.
        final id = state.activeTripId;
        if (id != null) {
          final end = state.track.isEmpty
              ? DateTime.now()
              : state.track.last.recordedAt;
          await ref.read(tripRepositoryProvider).finishTrip(id, end);
          state = state.copyWith(clearTrip: true, track: const []);
        }
        state = state.copyWith(status: LocationStatus.serviceDisabled);
      },
    );
  }

  /// Un fix très imprécis ne doit pas déplacer le marqueur alors qu'on tient
  /// déjà mieux : c'est ce qui faisait « sauter » la position à des kilomètres.
  /// On l'accepte quand même si on n'a rien, s'il améliore l'existant, ou si
  /// le dernier point est périmé.
  bool _accepts(GeoSample s) {
    final previous = state.last;
    if (previous == null) return true;
    final stale = s.recordedAt.difference(previous.recordedAt) > _staleAfter;

    // Saut impossible : refusé même quand la précision annoncée est bonne.
    // C'est le cas du rebond urbain — réflexion sur une façade — qui arrive
    // avec un ±10 m crédible et faisait sauter le marqueur d'une rue à
    // l'autre. Opposable seulement si la référence vaut quelque chose :
    // mesurer depuis un fix à ±3 km, ou après une longue coupure, ne prouve
    // rien.
    if (!stale &&
        previous.accuracyM <= kMaxUsableAccuracyM &&
        !isPlausibleJump(previous, s)) {
      return false;
    }

    if (s.accuracyM <= kMaxUsableAccuracyM) return true;
    if (s.accuracyM <= previous.accuracyM) return true;
    return stale;
  }

  static const _staleAfter = Duration(seconds: 30);

  Future<void> _onSample(GeoSample s) async {
    // Deux décisions distinctes, à ne pas confondre :
    //  - montrer ce point comme position courante (peut le refuser) ;
    //  - l'enregistrer dans le trajet (on accepte toujours).
    // Les avoir fusionnées produisait des trajets à zéro point là où le GPS
    // est peu précis — le filtre de distance de computeStats suffit.
    final movesMarker = _accepts(s);
    final degraded = s.accuracyM > kMaxUsableAccuracyM;
    final nextStatus =
        degraded ? LocationStatus.lowAccuracy : LocationStatus.ready;

    if (!movesMarker && state.status != nextStatus) {
      _trace('fix ±${s.accuracyM.round()} m non affiché, mais enregistré');
    } else if (nextStatus != state.status) {
      _trace('précision -> ${nextStatus.name} (±${s.accuracyM.round()} m)');
    }

    if (state.isRecording) {
      _track.add(s);
      _acc.add(s);
    }

    state = state.copyWith(
      last: movesMarker ? s : state.last,
      status: nextStatus,
      track: state.isRecording ? _trackView : state.track,
      stats: state.isRecording ? _acc.stats : state.stats,
    );

    final tripId = state.activeTripId;
    if (tripId != null) {
      await ref.read(tripRepositoryProvider).addPoint(tripId, s);
    }
  }

  /// Verrou posé de façon synchrone.
  ///
  /// `state.isRecording` ne suffit pas : il n'est vrai qu'APRÈS l'await de
  /// `startTrip`, donc deux appuis rapprochés créaient deux trajets, dont le
  /// premier restait ouvert à jamais.
  bool _busy = false;

  Future<void> startTrip() async {
    if (_busy || state.isRecording) return;
    _busy = true;
    try {
      // « Démarrer » lance aussi le véhicule fictif : en démo, un trajet
      // doit se dérouler exactement comme un vrai, options comprises.
      if (ref.read(demoModeProvider)) ref.read(routeSimulatorProvider).start();
      final id =
          await ref.read(tripRepositoryProvider).startTrip(DateTime.now());
      _resetTrack();

      // Amorcer avec la position courante.
      //
      // `distanceFilter` fait que l'OS n'émet rien tant qu'on n'a pas bougé
      // de 10 m : un trajet démarré à l'arrêt restait vide et se faisait
      // supprimer à la clôture. Un trajet doit au moins savoir d'où il part.
      final seed = state.last;
      if (seed != null) {
        _track.add(seed);
        _acc.add(seed);
        await ref.read(tripRepositoryProvider).addPoint(id, seed);
      }

      _trace('trajet $id démarré${seed == null ? '' : ' (point de départ)'}');
      // Écran maintenu éveillé pendant le trajet, comme toute app GPS : sans
      // ça, le téléphone se met en veille en pleine navigation. Le bouton
      // power physique éteint quand même — on ne le contrarie pas.
      _keepAwake(true);
      // Bascule le flux en service de premier plan : le trajet continue même
      // écran éteint / app en arrière-plan. Hors démo seulement.
      _relistenForBackground(true);
      state = state.copyWith(
        activeTripId: id,
        track: _trackView,
        stats: _acc.stats,
      );
    } finally {
      _busy = false;
    }
  }

  /// Empêche (ou rend) la mise en veille de l'écran. Toléré partout :
  /// `wakelock_plus` couvre Android, iOS et le web (`navigator.wakeLock`) ;
  /// une plateforme sans support avale l'erreur plutôt que de planter.
  void _keepAwake(bool on) {
    try {
      unawaited(
        (on ? WakelockPlus.enable() : WakelockPlus.disable())
            .catchError((_) {}),
      );
    } catch (_) {
      // Plateforme/test sans le plugin : la veille n'est pas critique.
    }
  }

  Future<void> stopTrip() async {
    if (_busy) return;
    final id = state.activeTripId;
    if (id == null) return;
    _busy = true;
    if (ref.read(demoModeProvider)) ref.read(routeSimulatorProvider).stop();
    try {
      final stats = state.stats;
      final pointCount = state.track.length;

      // Fermer l'état AVANT d'attendre la base : sinon un échantillon arrivé
      // pendant finishTrip s'insère après le figeage de la distance, ou pire
      // viole la clé étrangère si le trajet vide vient d'être supprimé.
      _resetTrack();
      state = state.copyWith(
        clearTrip: true,
        track: const [],
        stats: TripStats.empty,
      );

      await ref.read(tripRepositoryProvider).finishTrip(id, DateTime.now());
      _trace('trajet $id clos : $pointCount points, '
          '${stats.distanceLabel}, ${stats.durationLabel}');
    } finally {
      // Trajet fini : on rend la veille, la batterie n'a plus à rester en vie
      // pour l'écran, et le flux repasse en premier plan simple (fin de la
      // notification persistante).
      _keepAwake(false);
      _relistenForBackground(false);
      _busy = false;
    }
  }

  /// Réabonne le flux de position avec ou sans service de premier plan.
  ///
  /// Sans effet hors trajet (rien à écouter) et en démo (le flux fictif n'a
  /// pas de service de premier plan et redémarrerait pour rien).
  void _relistenForBackground(bool background) {
    if (_sub == null) return;
    if (ref.read(demoModeProvider)) return;
    _listen(background: background);
  }

  /// Bascule de source : clôt proprement l'enregistrement en cours et oublie
  /// la position, pour qu'aucun point démo ne se mêle à un trajet réel.
  Future<void> _switchSource() async {
    await stopTrip();
    _resetTrack();
    state = state.copyWith(
      clearLast: true,
      status: LocationStatus.notOptedIn,
      track: const [],
      stats: TripStats.empty,
    );
    _listen();
  }
}

/// Trace les transitions d'état sur le flux Logging du VM Service.
///
/// Visible dans DevTools, et lisible par un client VM Service : c'est ce qui
/// permet d'observer l'app en marche sans regarder l'écran.
void _trace(String message) => developer.log(message, name: 'gps');

final trackingProvider =
    NotifierProvider<TrackingController, TrackingState>(TrackingController.new);
