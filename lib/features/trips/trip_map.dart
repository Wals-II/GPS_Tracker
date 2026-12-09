import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../../core/geo_sample.dart';
import '../../core/map_tiles.dart';
import '../map/map_geojson.dart';

/// Carte d'un trajet terminé : la trace, son départ et son arrivée.
///
/// Non interactive en rotation : on regarde un trajet passé, pas une
/// navigation. Le cadrage se fait sur l'étendue de la trace.
class TripMap extends StatefulWidget {
  const TripMap({super.key, required this.samples});

  final List<GeoSample> samples;

  @override
  State<TripMap> createState() => _TripMapState();
}

class _TripMapState extends State<TripMap> {
  MapLibreMapController? _controller;

  static const _srcTrack = 'trip-track';
  static const _srcEnds = 'trip-ends';

  Future<void> _onStyleLoaded() async {
    final c = _controller;
    if (c == null || widget.samples.isEmpty) return;

    try {
      await c.addGeoJsonSource(
        _srcTrack,
        jsonDecode(trackGeoJson(widget.samples)) as Map<String, dynamic>,
      );
      await c.addGeoJsonSource(_srcEnds, _endsGeoJson());

      // Liseré blanc dessous, trace colorée dessus : sur un fond chargé, un
      // trait seul se perd dans les routes.
      await c.addLineLayer(
        _srcTrack,
        'trip-track-casing',
        const LineLayerProperties(
          lineColor: '#FFFFFF',
          lineWidth: 9,
          lineCap: 'round',
          lineJoin: 'round',
        ),
      );
      await c.addLineLayer(
        _srcTrack,
        'trip-track-line',
        const LineLayerProperties(
          lineColor: '#2E5E7E',
          lineWidth: 5,
          lineCap: 'round',
          lineJoin: 'round',
        ),
      );

      // Départ vert, arrivée rouge : la couleur vient d'une propriété de la
      // feature, pas de deux couches distinctes.
      await c.addCircleLayer(
        _srcEnds,
        'trip-ends-dots',
        const CircleLayerProperties(
          circleRadius: 7,
          circleColor: ['get', 'color'],
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2.5,
        ),
      );

      await _fitTrack();
    } catch (e, st) {
      developer.log('carte de trajet incomplète : $e',
          name: 'gps', stackTrace: st);
    }
  }

  Map<String, dynamic> _endsGeoJson() {
    final first = widget.samples.first;
    final last = widget.samples.last;
    return {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'properties': {'color': '#2E7D32'},
          'geometry': {
            'type': 'Point',
            'coordinates': [first.lon, first.lat],
          },
        },
        {
          'type': 'Feature',
          'properties': {'color': '#C62828'},
          'geometry': {
            'type': 'Point',
            'coordinates': [last.lon, last.lat],
          },
        },
      ],
    };
  }

  /// Cadre la trace entière.
  ///
  /// Un trajet parfaitement rectiligne a une étendue nulle sur un axe, ce que
  /// `newLatLngBounds` refuse : on élargit d'un minimum.
  Future<void> _fitTrack() async {
    final c = _controller;
    if (c == null || widget.samples.length < 2) return;

    var minLat = widget.samples.first.lat;
    var maxLat = minLat;
    var minLon = widget.samples.first.lon;
    var maxLon = minLon;

    for (final s in widget.samples) {
      if (s.lat < minLat) minLat = s.lat;
      if (s.lat > maxLat) maxLat = s.lat;
      if (s.lon < minLon) minLon = s.lon;
      if (s.lon > maxLon) maxLon = s.lon;
    }

    const minSpan = 0.0005; // ~55 m
    if (maxLat - minLat < minSpan) {
      final mid = (maxLat + minLat) / 2;
      minLat = mid - minSpan / 2;
      maxLat = mid + minSpan / 2;
    }
    if (maxLon - minLon < minSpan) {
      final mid = (maxLon + minLon) / 2;
      minLon = mid - minSpan / 2;
      maxLon = mid + minSpan / 2;
    }

    await c.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLon),
          northeast: LatLng(maxLat, maxLon),
        ),
        left: 32,
        right: 32,
        top: 32,
        bottom: 32,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final first = widget.samples.isEmpty ? null : widget.samples.first;

    return MapLibreMap(
      styleString: kLibertyStyleUrl,
      initialCameraPosition: CameraPosition(
        target: first == null
            ? const LatLng(48.8584, 2.2945)
            : LatLng(first.lat, first.lon),
        zoom: 13,
      ),
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      compassEnabled: false,
      attributionButtonPosition: AttributionButtonPosition.bottomRight,
      onMapCreated: (c) => _controller = c,
      onStyleLoadedCallback: () => unawaited(_onStyleLoaded()),
    );
  }
}
