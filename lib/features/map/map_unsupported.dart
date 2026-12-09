import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Vrai sur les plateformes où le moteur de carte ne sait pas rendre.
///
/// `maplibre_gl` ne cible qu'Android, iOS et le Web. Sur Windows, Linux et
/// macOS il se construit sans erreur mais n'affiche rien : une surface vide,
/// impossible à distinguer d'une panne.
bool get mapEngineUnsupported {
  if (kIsWeb) return false;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => false,
    _ => true,
  };
}

/// Remplace la carte là où elle ne peut pas s'afficher.
///
/// Dire pourquoi vaut mieux qu'un rectangle noir : l'utilisateur saurait
/// seulement que « ça ne marche pas ».
class MapUnsupportedNotice extends StatelessWidget {
  const MapUnsupportedNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.map_outlined, size: 56, color: scheme.outline),
              const SizedBox(height: 20),
              Text(
                'Carte indisponible sur cette plateforme',
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                'Le moteur de carte vectoriel — celui qui permet la vue '
                'inclinée et les bâtiments en relief — ne fonctionne que sur '
                'Android, iOS et dans un navigateur.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Text(
                'Tout le reste fonctionne ici : enregistrement des trajets, '
                'historique, calcul d’itinéraire, export GPX.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
