import 'package:flutter/material.dart';

/// Rendu 3D d'un véhicule : image **pré-rendue** (modèle Kenney Car Kit rendu
/// en 3D hors-ligne, vue 3/4, ombre), recolorée par carrosserie.
///
/// Pas de moteur 3D à l'exécution — les moteurs Flutter gratuits (flutter_cube,
/// model-viewer) rendent mal ou buguent sur web. Une image est stable partout,
/// légère, sans artefact, tout en gardant le vrai look 3D. Un rendu existe par
/// couleur de carrosserie : `assets/vehicles3d_png/<modele>_<couleur>.png`.
class Vehicle3dView extends StatelessWidget {
  const Vehicle3dView({
    super.key,
    required this.model,
    this.color,
    this.size = 64,
  });

  /// Nom du modèle (sans extension), cf. `carKit3dModel`.
  final String model;

  /// Nom de couleur (`red`/`blue`/…), cf. `vehicleColorName`. `null` = défaut.
  final String? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final withColor = color == null
        ? 'assets/vehicles3d_png/$model.png'
        : 'assets/vehicles3d_png/${model}_$color.png';
    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        withColor,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        // Si la variante couleur manque, on retombe sur le rendu par défaut.
        errorBuilder: (_, __, ___) => Image.asset(
          'assets/vehicles3d_png/$model.png',
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
