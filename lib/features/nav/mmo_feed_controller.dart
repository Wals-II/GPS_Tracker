/// Pilote le flux communautaire : poll périodique autour de la position, puis
/// réconciliation dans la base des repères. Éteint par défaut.
///
/// Volontairement simple : un Timer, pas de machine à états. À chaque tick il
/// lit la dernière position connue (via [position]), interroge la source autour, et
/// pousse le résultat dans [MarkerRepository.syncCommunity]. Un échec (réseau, 403)
/// est ravalé et journalisé : le flux réessaie au tick suivant, il ne casse
/// jamais l'app.
library;

import 'dart:async';
import 'dart:developer' as developer;

import '../../core/geo_sample.dart';
import '../../data/marker_repository.dart';
import '../../routing/mmo_service.dart';

class CommunityFeed {
  CommunityFeed({
    required CommunityFeedService service,
    required MarkerRepository markers,
    required GeoSample? Function() position,
    Duration interval = const Duration(seconds: 60),
    String env = 'row',
  })  : _service = service,
        _markers = markers,
        _position = position,
        _env = env,
        _interval = interval;

  final CommunityFeedService _service;
  final MarkerRepository _markers;
  final GeoSample? Function() _position;
  final Duration _interval;
  final String _env;

  Timer? _timer;
  bool _enCours = false;

  bool get running => _timer != null;

  /// Démarre le poll. Un premier tour part tout de suite pour ne pas attendre
  /// une minute avant le premier repère. Idempotent.
  void start() {
    if (_timer != null) return;
    unawaited(_tick());
    _timer = Timer.periodic(_interval, (_) => unawaited(_tick()));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() => stop();

  Future<void> _tick() async {
    // Pas de position → rien à interroger. On attendra le prochain fix.
    final p = _position();
    if (p == null || _enCours) return;
    _enCours = true;
    try {
      final intents = await _service.around(lat: p.lat, lon: p.lon, env: _env);
      final r = await _markers.syncCommunity(intents);
      developer.log(
        'Flux: +${r.ajoutes} ~${r.confirmes} -${r.supprimes} '
        '(${intents.length} reçus)',
        name: 'cfeed',
      );
    } catch (e) {
      developer.log('Flux tick échoué: $e', name: 'cfeed');
    } finally {
      _enCours = false;
    }
  }
}
