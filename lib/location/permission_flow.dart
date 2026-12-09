import 'package:geolocator/geolocator.dart';

import '../core/location_state.dart';

/// Séquence de permission, premier plan uniquement.
///
/// La permission « toujours » (arrière-plan) n'est jamais demandée ici :
/// Apple et Google rejettent une app qui la réclame sans usage visible.
/// Elle ne sera demandée que le jour où le suivi en arrière-plan existe,
/// et seulement après une action explicite de l'utilisateur.
class PermissionFlow {
  const PermissionFlow();

  /// Vérifie, demande si besoin, et traduit le résultat en état d'écran.
  Future<LocationStatus> request() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationStatus.serviceDisabled;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    return switch (permission) {
      LocationPermission.denied => LocationStatus.denied,
      LocationPermission.deniedForever => LocationStatus.deniedForever,
      LocationPermission.whileInUse ||
      LocationPermission.always =>
        LocationStatus.ready,
      LocationPermission.unableToDetermine => LocationStatus.denied,
    };
  }

  /// Ouvre les réglages système. Seule issue après un refus définitif.
  ///
  /// Non implémenté sur desktop par geolocator : on échoue en silence plutôt
  /// que de laisser remonter une exception dans un onPressed.
  Future<void> openSystemSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {
      // Desktop : l'écran d'explication donne le chemin manuel.
    }
  }

  Future<void> openLocationSettings() async {
    try {
      await Geolocator.openLocationSettings();
    } catch (_) {
      // Idem.
    }
  }
}
