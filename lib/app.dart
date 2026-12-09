
import 'package:flutter/material.dart';

import 'features/map/map_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/trips/trips_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers.dart';

/// Ardoise-bleue plutôt que teal : le teal se confond avec la végétation du
/// fond de carte OSM, et n'entre pas en conflit avec le rouge d'enregistrement.
const _seed = Color(0xFF2E5E7E);

ThemeData buildTheme(Brightness brightness) {
  final cs = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness);
  final base = Typography.material2021(colorScheme: cs);

  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    scaffoldBackgroundColor: cs.surface,
    textTheme: (brightness == Brightness.dark ? base.white : base.black)
        .copyWith(
      // Chiffres à largeur fixe : sans ça la carte de statistiques tressaute
      // à chaque mise à jour, la distance changeant de largeur.
      displaySmall: const TextStyle(
        fontSize: 34,
        fontWeight: FontWeight.w700,
        height: 1,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      titleMedium: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
      labelSmall: const TextStyle(
        fontSize: 11,
        letterSpacing: 0.8,
        fontWeight: FontWeight.w500,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      // Légèrement translucide : la carte reste devinée sous le panneau.
      color: cs.surfaceContainerHigh.withValues(alpha: 0.92),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: cs.surfaceContainer,
      elevation: 0,
    ),
  );
}

class GpsTrackerApp extends ConsumerWidget {
  const GpsTrackerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'GPS Tracker',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      // Sombre imposé pendant un trajet de nuit, quel que soit le réglage du
      // système : un téléphone resté en thème clair éblouit dans l'habitacle
      // et détruit l'adaptation nocturne de l'œil. Beaucoup de gens ne
      // basculent jamais leur téléphone en sombre.
      themeMode:
          ref.watch(navDarkProvider) ? ThemeMode.dark : ThemeMode.system,
      home: const _Shell(),
    );
  }
}

class _Shell extends StatefulWidget {
  const _Shell();

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  int _index = 0;

  static const _pages = [MapScreen(), TripsScreen(), SettingsScreen()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.map_outlined), label: 'Carte'),
          NavigationDestination(
              icon: Icon(Icons.route_outlined), label: 'Trajets'),
          NavigationDestination(
              icon: Icon(Icons.settings_outlined), label: 'Réglages'),
        ],
      ),
    );
  }
}
