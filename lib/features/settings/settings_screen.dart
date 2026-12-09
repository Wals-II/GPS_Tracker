import '../../core/sound_mode.dart';
import 'package:flutter/material.dart';
import '../nav/live_map_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../fuel/fuel_profile_screen.dart';
import '../fuel/fuel_stations_controller.dart';
import '../map/spike_3d_screen.dart';
import '../markers/markers_screen.dart';
import '../skins/skins_screen.dart';
import 'voice_picker.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demo = ref.watch(demoModeProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('Personnalisation'),
            subtitle: const Text(
              'Couleur et style du trajet, véhicule. Gagne des points en '
              'répondant aux alertes.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SkinsScreen()),
            ),
          ),
          const Divider(),
          SwitchListTile(
            value: demo,
            onChanged: (v) =>
                ref.read(demoModeProvider.notifier).state = v,
            title: const Text('Mode démo'),
            subtitle: const Text(
              'Rejoue une trace fictive au lieu du GPS. Sert à tester '
              'sans se déplacer.',
            ),
            secondary: const Icon(Icons.videogame_asset_outlined),
          ),
          const ListTile(
            leading: Icon(Icons.record_voice_over),
            title: Text('Son'),
            subtitle: Text(
              'Voix : manœuvres + repères. Bip : silencieux sauf un bip à '
              'l\'approche d\'un repère. Muet : rien.',
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<SoundMode>(
              segments: const [
                ButtonSegment(
                  value: SoundMode.voice,
                  icon: Icon(Icons.volume_up),
                  label: Text('Voix'),
                ),
                ButtonSegment(
                  value: SoundMode.chime,
                  icon: Icon(Icons.notifications_active),
                  label: Text('Bip'),
                ),
                ButtonSegment(
                  value: SoundMode.silent,
                  icon: Icon(Icons.volume_off),
                  label: Text('Muet'),
                ),
              ],
              selected: {ref.watch(soundModeProvider)},
              onSelectionChanged: (s) =>
                  ref.read(soundModeProvider.notifier).state = s.first,
            ),
          ),
          SwitchListTile(
            value: ref.watch(markerAlertsEnabledProvider),
            onChanged: (v) =>
                ref.read(markerAlertsEnabledProvider.notifier).state = v,
            title: const Text('Alerte sur mes repères'),
            subtitle: const Text(
              'Prévient à l’approche d’un repère que tu as posé. '
              'La distance s’allonge avec la vitesse.',
            ),
            secondary: const Icon(Icons.notifications_active_outlined),
          ),
          SwitchListTile(
            value: ref.watch(communityFeedEnabledProvider),
            onChanged: (v) =>
                ref.read(communityFeedEnabledProvider.notifier).state = v,
            title: const Text('Alertes communautaires'),
            subtitle: const Text(
              'Affiche police, accidents, dangers, animaux et travaux '
              'signalés autour de toi, avec leur heure. Nécessite Internet '
              '(4G ou Wi-Fi).',
            ),
            secondary: const Icon(Icons.groups_outlined),
          ),
          ListTile(
            leading: const Icon(Icons.public),
            title: const Text('Carte live communautaire'),
            subtitle: const Text(
              'Police, accidents et dangers en temps réel, monde '
              'entier. Nécessite Internet.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const LiveMapScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.record_voice_over_outlined),
            title: const Text('Voix du guidage'),
            subtitle: const Text(
              'Choisir parmi les voix installées sur l’appareil.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const VoicePickerScreen(),
              ),
            ),
          ),
          SwitchListTile(
            value: ref.watch(speedLimitEnabledProvider),
            onChanged: (v) =>
                ref.read(speedLimitEnabledProvider.notifier).state = v,
            title: const Text('Limitation de vitesse'),
            subtitle: const Text(
              'Affiche la limitation de la route, d’après OpenStreetMap. '
              'La donnée manque sur certaines voies : le panneau réel prime.',
            ),
            secondary: const Icon(Icons.speed),
          ),
          ListTile(
            leading: const Icon(Icons.local_gas_station),
            title: const Text('Mon véhicule'),
            subtitle: const Text(
              'Carburant, consommation, prix — pour estimer le coût des '
              'trajets',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const FuelProfileScreen(),
              ),
            ),
          ),
          SwitchListTile(
            value: ref.watch(trafficEnabledProvider),
            onChanged: (v) =>
                ref.read(trafficEnabledProvider.notifier).state = v,
            title: const Text('Trafic temps réel'),
            subtitle: const Text(
              'Bouchons et temps réel (TomTom). Couper économise le quota ; '
              'le routage reste disponible sans trafic.',
            ),
            secondary: const Icon(Icons.traffic_outlined),
          ),
          SwitchListTile(
            value: ref.watch(fuelStationsEnabledProvider),
            onChanged: (v) =>
                ref.read(fuelStationsEnabledProvider.notifier).state = v,
            title: const Text('Stations-service'),
            subtitle: const Text(
              'Affiche les stations et leurs prix autour de toi (France), '
              'mis à jour chaque jour. Nécessite Internet.',
            ),
            secondary: const Icon(Icons.local_gas_station_outlined),
          ),
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: const Text('Mes repères'),
            subtitle: const Text('Relire et supprimer les repères posés.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const MarkersScreen()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.view_in_ar),
            title: const Text('Essai vue 3D'),
            subtitle: const Text(
              'Perspective inclinée et bâtiments en relief. '
              'Écran d’essai, non relié au reste de l’app.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const Spike3DScreen()),
            ),
          ),
          const Divider(),
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Tes données'),
            subtitle: Text(
              'Les positions sont stockées uniquement sur cet appareil. '
              'Aucun serveur, aucun compte, aucun partage automatique.',
            ),
          ),
          ListTile(
            leading: Icon(
              Icons.delete_forever,
              color: Theme.of(context).colorScheme.error,
            ),
            title: const Text('Supprimer toutes mes données'),
            subtitle: const Text('Efface définitivement tous les trajets.'),
            onTap: () => _confirmWipe(context, ref),
          ),
          const Divider(),
          const AboutListTile(
            icon: Icon(Icons.info_outline),
            applicationName: 'GPS Tracker',
            applicationVersion: '0.1.0',
            aboutBoxChildren: [
              Text(
                'Cartographie © contributeurs OpenStreetMap.\n\n'
                'La position vient de l\'API de localisation du système, '
                'qui combine satellites GNSS, Wi-Fi et réseau cellulaire '
                'selon ce qui est disponible.',
              ),
            ],
            // Sans ce libellé, Flutter affiche « About GPS Tracker »
            // en anglais.
            child: Text('À propos'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmWipe(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tout supprimer ?'),
        content: const Text(
          'Tous les trajets et toutes les positions seront effacés. '
          'Cette action est irréversible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );

    if (ok != true) return;
    await ref.read(tripRepositoryProvider).deleteEverything();
    // Les repères sont aussi des positions : « supprimer toutes mes
    // données » doit les emporter, sinon la promesse est fausse.
    await ref.read(markerRepositoryProvider).deleteAll();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Données supprimées.')),
      );
    }
  }
}
