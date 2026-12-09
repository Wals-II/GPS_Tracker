import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/location_state.dart';

/// Écran affiché à la place de la carte tant que la localisation n'est pas
/// utilisable. Il explique *pourquoi* avant que le système ne demande —
/// c'est ce que Google et Apple exigent pour valider l'app.
class RationaleView extends StatelessWidget {
  const RationaleView({
    super.key,
    required this.status,
    required this.onEnable,
    required this.onOpenSettings,
  });

  final LocationStatus status;
  final VoidCallback onEnable;
  final VoidCallback onOpenSettings;

  /// Sur desktop, un refus vient d'un réglage global du système, pas d'une
  /// boîte de dialogue de l'app : il faut indiquer le chemin exact.
  static String? get _desktopHint {
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.windows =>
        'Windows : Paramètres → Confidentialité et sécurité → Localisation, '
            'puis active « Services de localisation » ET « Autoriser les '
            'applications de bureau à accéder à votre position ».',
      TargetPlatform.macOS =>
        'macOS : Réglages Système → Confidentialité et sécurité → '
            'Service de localisation.',
      TargetPlatform.linux =>
        "Linux : geolocator n'a pas d'implémentation sur cette "
            'plateforme. Utilise le mode démo ou une autre cible.',
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final blocked = status == LocationStatus.deniedForever;
    final refused = blocked || status == LocationStatus.denied;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              blocked ? Icons.location_disabled : Icons.my_location,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 24),
            Text(status.title,
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            Text(
              status.message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Ta position reste sur cet appareil. Aucune donnée envoyée '
              'à un serveur.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (refused && _desktopHint != null) ...[
              const SizedBox(height: 16),
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _desktopHint!,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: blocked ? onOpenSettings : onEnable,
              icon: Icon(blocked ? Icons.settings : Icons.check),
              label: Text(blocked ? 'Ouvrir les réglages' : 'Activer'),
            ),
          ],
        ),
      ),
    );
  }
}
