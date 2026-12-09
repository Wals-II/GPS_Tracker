/// Carte live communautaire : ouvre la live-map de Waze dans le VRAI navigateur
/// du téléphone (Chrome/Safari), centrée sur ta position.
///
/// Pourquoi pas une WebView embarquée : Waze protège sa couche d'alertes par un
/// reCAPTCHA Enterprise score-based. Un contexte embarqué/automatisé est noté
/// « bot » → l'API alertes répond 403 → la carte s'affiche mais SANS icônes
/// (prouvé : georss 403 en boucle). Le vrai navigateur, lui, porte ta session
/// réelle → score haut → alertes + bouchons visibles (constaté à la main).
///
/// D'où : on LANCE le navigateur, on n'embarque pas. Même logique que la
/// redirection pleine page d'un paiement — on remet l'utilisateur dans un vrai
/// contexte, on ne le simule pas.
///
/// "Réparer en quelques secondes" si Waze change l'URL : édite kLiveMapBase.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../map/map_controller.dart';

/// Endpoint racine de la carte live. Un seul point à changer si Waze bouge.
const String kLiveMapBase = 'https://www.waze.com/fr/live-map';

/// URL centrée sur (lat, lon).
Uri liveMapUrl(double lat, double lon, {int zoom = 15}) =>
    Uri.parse(kLiveMapBase).replace(queryParameters: {
      'lat': lat.toStringAsFixed(6),
      'lon': lon.toStringAsFixed(6),
      'zoom': '$zoom',
    });

class LiveMapScreen extends ConsumerWidget {
  const LiveMapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = ref.watch(trackingProvider).last;
    final aFix = pos != null;
    // Position par défaut si aucun fix : Paris, le temps d'accrocher le GPS.
    final url = liveMapUrl(pos?.lat ?? 48.8566, pos?.lon ?? 2.3522);

    return Scaffold(
      appBar: AppBar(title: const Text('Carte live communautaire')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.public, size: 56),
              const SizedBox(height: 20),
              Text(
                'Police, accidents, dangers et bouchons en temps réel, '
                'monde entier.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text(
                aFix
                    ? 'La carte s’ouvre dans ton navigateur, centrée sur ta '
                        'position. Les alertes s’affichent dans ta vraie session.'
                    : 'Aucune position GPS pour l’instant : la carte s’ouvrira '
                        'sur une vue par défaut.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () =>
                    launchUrl(url, mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Ouvrir la carte live'),
              ),
              const SizedBox(height: 8),
              Text(
                'S’ouvre dans Chrome/Safari : c’est ce qui permet aux alertes '
                'de s’afficher (une vue intégrée serait bloquée par Waze).',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).hintColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
