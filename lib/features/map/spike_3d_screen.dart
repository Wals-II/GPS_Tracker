import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

/// Écran d'essai : prouve que la perspective inclinée et les bâtiments
/// extrudés fonctionnent réellement, avant d'engager la migration.
///
/// Jetable. Il n'est relié à rien de l'application : ni position, ni
/// itinéraire, ni base. Son seul rôle est de répondre par oui ou non à
/// « la vue vers l'avant est-elle possible ici ».
class Spike3DScreen extends StatefulWidget {
  const Spike3DScreen({super.key});

  @override
  State<Spike3DScreen> createState() => _Spike3DScreenState();
}

class _Spike3DScreenState extends State<Spike3DScreen> {
  MapLibreMapController? _controller;
  double _tilt = 55;
  double _bearing = 0;
  String _status = 'chargement du style…';

  /// Style vectoriel gratuit, sans clé d'API. Il embarque déjà une couche
  /// `building-3d` en `fill-extrusion` : aucun ajout nécessaire.
  static const _style = 'https://tiles.openfreemap.org/styles/liberty';

  Future<void> _apply() async {
    final c = _controller;
    if (c == null) return;
    await c.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: const LatLng(48.8566, 2.3522),
          zoom: 16.5,
          tilt: _tilt,
          bearing: _bearing,
        ),
      ),
      duration: const Duration(milliseconds: 600),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Essai perspective 3D')),
      body: Stack(
        children: [
          MapLibreMap(
            styleString: _style,
            initialCameraPosition: const CameraPosition(
              target: LatLng(48.8566, 2.3522),
              zoom: 16.5,
              tilt: 55,
            ),
            tiltGesturesEnabled: true,
            rotateGesturesEnabled: true,
            onMapCreated: (c) => _controller = c,
            onStyleLoadedCallback: () =>
                setState(() => _status = 'style chargé — bâtiments à z ≥ 14'),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_status),
                    Row(
                      children: [
                        const SizedBox(width: 70, child: Text('Inclinaison')),
                        Expanded(
                          child: Slider(
                            value: _tilt,
                            max: 60,
                            divisions: 12,
                            label: '${_tilt.round()}°',
                            onChanged: (v) => setState(() => _tilt = v),
                            onChangeEnd: (_) => _apply(),
                          ),
                        ),
                        Text('${_tilt.round()}°'),
                      ],
                    ),
                    Row(
                      children: [
                        const SizedBox(width: 70, child: Text('Cap')),
                        Expanded(
                          child: Slider(
                            value: _bearing,
                            max: 359,
                            divisions: 36,
                            label: '${_bearing.round()}°',
                            onChanged: (v) => setState(() => _bearing = v),
                            onChangeEnd: (_) => _apply(),
                          ),
                        ),
                        Text('${_bearing.round()}°'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
