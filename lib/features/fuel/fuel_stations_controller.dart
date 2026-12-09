/// Pilotage des stations-service : service, interrupteur et chargement
/// débouncé par la distance, sur le modèle des contrôleurs de radars OSM
/// (`danger_zone_controller.dart`).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fuel_station.dart';
import '../../core/route.dart' show RoutePoint, distanceBetween;
import '../../providers.dart';
import '../map/map_controller.dart';
import 'fuel_station_service.dart';

final fuelStationServiceProvider = Provider<FuelStationService>(
  (ref) => FuelStationService(ref.watch(httpClientProvider)),
);

/// Affichage des stations-service activable. Éteint par défaut : c'est une
/// couche optionnelle, pas affichée tant que l'utilisateur ne l'a pas demandée.
final fuelStationsEnabledProvider = StateProvider<bool>((ref) => false);

/// Stations proches de la position courante, rechargées seulement quand on
/// s'est assez déplacé — inutile de marteler l'open data en restant sur place.
final nearbyStationsProvider =
    NotifierProvider<NearbyStationsController, List<FuelStation>>(
  NearbyStationsController.new,
);

class NearbyStationsController extends Notifier<List<FuelStation>> {
  RoutePoint? _dernierFetch;
  bool _enCours = false;

  @override
  List<FuelStation> build() {
    ref.listen(trackingProvider, (_, next) {
      final p = next.last;
      if (p == null) return;
      if (!ref.read(fuelStationsEnabledProvider)) return;
      // Re-télécharge seulement après ~3 km de déplacement.
      final ici = RoutePoint(p.lat, p.lon);
      if (_dernierFetch != null && distanceBetween(_dernierFetch!, ici) < 3000) {
        return;
      }
      _dernierFetch = ici;
      unawaited(_charger(p.lat, p.lon));
    });

    // L'interrupteur vient d'être activé alors qu'on a déjà une position : le
    // listener ne se déclenche pas rétroactivement, on amorce donc ici.
    ref.listen(fuelStationsEnabledProvider, (_, enabled) {
      if (!enabled) {
        _dernierFetch = null;
        if (state.isNotEmpty) state = const [];
        return;
      }
      final p = ref.read(trackingProvider).last;
      if (p == null) return;
      _dernierFetch = RoutePoint(p.lat, p.lon);
      unawaited(_charger(p.lat, p.lon));
    });

    return const [];
  }

  Future<void> _charger(double lat, double lon) async {
    if (_enCours) return;
    _enCours = true;
    try {
      state = await ref
          .read(fuelStationServiceProvider)
          .around(lat: lat, lon: lon);
    } catch (_) {
      // Jamais bloquant : on garde ce qu'on avait, on réessaiera au prochain
      // déplacement.
    } finally {
      _enCours = false;
    }
  }
}
