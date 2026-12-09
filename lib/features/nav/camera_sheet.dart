import 'package:flutter/material.dart';

import '../../core/speed_camera.dart';

/// Libellé lisible d'un contrôle. On dit « Police » plutôt que « radar » :
/// certains pays interdisent le mot « radar » mais autorisent « police ».
String cameraLabel(CameraType t) => switch (t) {
      CameraType.fixed => 'Police',
      CameraType.section => 'Contrôle de vitesse moyenne',
      CameraType.mobile => 'Police mobile',
      CameraType.redLight => 'Police (feu rouge)',
      CameraType.turret => 'Police',
      CameraType.other => 'Police',
    };

/// Fiche d'un radar touché sur la carte : type, route, limite, longueur de
/// tronçon. Fermée en balayant vers le bas.
Future<void> showCameraInfo(BuildContext context, SpeedCamera cam) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => _CameraSheet(cam),
  );
}

class _CameraSheet extends StatelessWidget {
  const _CameraSheet(this.cam);

  final SpeedCamera cam;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.speed_outlined, color: Color(0xFFFF6D00)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(cameraLabel(cam.type),
                      style: theme.textTheme.titleLarge),
                ),
              ],
            ),
            if (cam.road != null && cam.road!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(cam.road!, style: theme.textTheme.bodyMedium),
            ],
            if (cam.limitKmh != null) ...[
              const SizedBox(height: 10),
              Text('Limite ${cam.limitKmh} km/h',
                  style: theme.textTheme.titleMedium),
            ],
            if (cam.sectionLengthM != null && cam.sectionLengthM! > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Tronçon ${(cam.sectionLengthM! / 1000).toStringAsFixed(1)} km',
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
