import 'dart:async';
import 'dart:convert';
import 'dart:math' show Point;
import 'dart:typed_data';
import 'dart:ui';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../../core/camera_pan.dart';
import '../../core/route_bounds.dart';
import '../../core/geo_sample.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../core/economy.dart' show carKit3dModel, vehicleColorName;
import '../../core/map_tiles.dart';
import '../../core/route.dart' as core;
import '../skins/vehicle_painter.dart' show renderVehiclePng;
import 'map_geojson.dart';

/// Ce que la carte doit afficher à un instant donné.
///
/// Objet immuable et comparable : c'est lui qui permet de ne pousser au
/// moteur que ce qui a réellement changé. Reconstruire les sources GeoJSON à
/// chaque frame ferait scintiller la carte et viderait la batterie.
@immutable
class MapScene {
  const MapScene({
    this.track = const [],
    this.route = const [],
    this.congestion = const [],
    this.alternatives = const [],
    this.user,
    this.accuracyM,
    this.destination,
    this.markers = const [],
    this.cameras = const [],
    this.stations = const [],
    this.routeColor = '#1BB552',
    this.lineStyle = 'solid',
    this.vehicleStyle = 'arrow',
    this.vehicleWheel = 'standard',
    this.vehicleWheelColor = '#C9CED6',
    this.vehicleColorHex = '#9AA3AD',
    this.vehicleUnderglow = 'off',
    this.vehicleTopper = 'none',
    this.vehicleFlag = 'FR',
  });

  final List<GeoSample> track;
  final List<core.RoutePoint> route;

  /// Portions encombrées de [route], à colorer par-dessus le tracé façon Waze.
  /// Les index renvoient aux mêmes points que [route].
  final List<core.CongestionSection> congestion;

  /// Itinéraires alternatifs à dessiner sous le trajet actif (plan d'ensemble).
  final List<List<core.RoutePoint>> alternatives;

  /// Radars (zones de danger) à dessiner : position + origine (`world` vrai pour
  /// OSM/monde, faux pour la France officielle), qui pilote la couleur.
  final List<({double lat, double lon, bool world})> cameras;

  /// Stations-service à dessiner : position seule (les prix ne servent qu'à la
  /// fiche, ouverte au tap). Mémoïsé comme les radars.
  final List<({double lat, double lon})> stations;
  final GeoSample? user;
  final double? accuracyM;
  final core.RoutePoint? destination;

  /// Repères personnels : identifiant, position, catégorie.
  final List<MapMarker> markers;

  /// Skin du tracé équipé : couleur `#RRGGBB`, style (`solid`/`dashed`/`neon`)
  /// et apparence du véhicule (`arrow`/`dot`/`car`/`moto`). Pilotés par
  /// l'économie ; valeurs d'origine par défaut.
  final String routeColor;
  final String lineStyle;

  /// Combo complet du véhicule équipé, rendu comme marqueur de position.
  /// [vehicleStyle] porte la carrosserie (`body`) ; les autres champs
  /// complètent ce qu'attend `renderVehiclePng`.
  final String vehicleStyle;
  final String vehicleWheel;
  final String vehicleWheelColor;
  final String vehicleColorHex;
  final String vehicleUnderglow;
  final String vehicleTopper;
  final String vehicleFlag;
}

/// Surface de carte vectorielle, inclinable.
///
/// Remplace le rendu raster à plat : la perspective et les bâtiments en
/// relief exigent un moteur qui projette de la géométrie sur le GPU, ce
/// qu'un canvas 2D ne peut pas faire.
class MapLibreSurface extends StatefulWidget {
  const MapLibreSurface({
    super.key,
    required this.scene,
    required this.navMode,
    this.dark = false,
    this.onLongPress,
    this.onMarkerTap,
    this.onCameraTap,
    this.onStationTap,
    this.onAltRouteTap,
    this.onMapMoved,
    this.onUserGesture,
    this.onReady,
  });

  final MapScene scene;

  /// En navigation : caméra inclinée, orientée dans le sens de marche.
  final bool navMode;

  /// Fond de carte sombre. Assorti au thème de nuit, il évite le rectangle
  /// blanc éblouissant au volant.
  final bool dark;

  final void Function(core.RoutePoint point)? onLongPress;
  final void Function(int markerId)? onMarkerTap;

  /// Tap sur un radar tracé sur la carte : donne son index dans
  /// [MapScene.cameras].
  final void Function(int cameraIndex)? onCameraTap;

  /// Tap sur une station-service tracée sur la carte : donne son index dans
  /// [MapScene.stations].
  final void Function(int stationIndex)? onStationTap;

  /// Tap sur un itinéraire alternatif tracé sur la carte : donne son index dans
  /// [MapScene.alternatives].
  final void Function(int altIndex)? onAltRouteTap;

  /// Caméra déplacée : centre (lat, lon) et zoom courants. Sert à charger les
  /// radars de la zone regardée. Appelé souvent — à débouncer côté appelant.
  final void Function(double lat, double lon, double zoom)? onMapMoved;
  final VoidCallback? onUserGesture;
  final VoidCallback? onReady;

  @override
  State<MapLibreSurface> createState() => MapLibreSurfaceState();
}

class MapLibreSurfaceState extends State<MapLibreSurface> {
  MapLibreMapController? _controller;
  bool _styleReady = false;

  /// Raison d'un échec de chargement, à afficher.
  ///
  /// Le moteur télécharge maplibre-gl-js et le style au démarrage. Si l'un
  /// des deux échoue, aucune exception ne remonte jusqu'à Flutter : la
  /// surface reste simplement noire, indiscernable d'une panne de l'app.
  String? _failure;

  Timer? _loadWatchdog;

  /// Au-delà, on considère que le style ne viendra pas.
  static const _loadTimeout = Duration(seconds: 15);

  /// Dernier contenu poussé, par source. Sert à ne réécrire que sur
  /// changement réel.
  final _pushed = <String, String>{};

  // --- Détection du déplacement à la main --------------------------------
  //
  // Dernière cible qu'on a **commandée** à la caméra. Comparée à sa position
  // réelle sur `onCameraMove` : un écart franc trahit un glissement du doigt,
  // qu'on signale par `onUserGesture` pour relâcher le suivi.
  double? _cmdLat;
  double? _cmdLon;

  /// Dernier zoom réel observé, réappliqué par le suivi de consultation pour
  /// préserver le zoom choisi par l'utilisateur.
  double? _lastCamZoom;

  /// Mémo du GeoJSON des radars : avec ~77 000 points, le re-sérialiser à chaque
  /// synchro (pour comparer au cache) coûterait trop. On garde le résultat tant
  /// que la liste (même référence) ne change pas.
  List<({double lat, double lon, bool world})>? _lastCamerasRef;

  /// Mémo du GeoJSON des stations, même raison que les radars.
  List<({double lat, double lon})>? _lastStationsRef;
  String? _lastStationsJson;

  // Dernier skin de tracé appliqué : on ne repeint la couche que lorsqu'il
  // change vraiment, pas à chaque frame.
  String? _lastRouteColor;
  String? _lastLineStyle;
  String? _lastCamerasJson;

  /// Mémo du GeoJSON des portions encombrées : on ne le reconstruit que quand
  /// la liste de sections OU le tracé qu'elles indexent change (référence).
  List<core.CongestionSection>? _lastCongestionRef;
  List<core.RoutePoint>? _lastCongestionRouteRef;
  String? _lastCongestionJson;

  // Dernier combo de véhicule rastérisé en marqueur, et compteur d'images : on
  // ne régénère le PNG que lorsque le combo change vraiment (jamais par frame),
  // et chaque nouvelle image porte un nom unique car `addImage` refuse d'écraser
  // un nom déjà enregistré.
  String? _lastVehicleKey;
  int _vehImageSeq = 0;

  /// Point de contact initial du doigt, pour repérer un glissement.
  ///
  /// La détection géométrique (`_onCameraMove`) ne suffit pas en navigation :
  /// le ticker vise la caméra à 30 Hz et la recolle sur le véhicule avant que
  /// l'écart n'atteigne le seuil, si bien qu'un glissement lent n'était jamais
  /// vu et qu'on restait collé à sa position. On observe donc le doigt
  /// directement, via un `Listener` passif qui ne consomme rien.
  Offset? _dragOrigin;
  bool _dragReleased = false;
  int _activePointers = 0;

  /// Fenêtre pendant laquelle nos propres animations de caméra sont en cours :
  /// on n'y détecte aucun geste, sinon un recentrage animé (qui part de loin
  /// et converge) passerait pour un déplacement de l'utilisateur.
  DateTime _selfMoveUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// Position « vivante » du marqueur, poussée par la boucle d'estime à la
  /// fréquence d'affichage.
  ///
  /// Prioritaire sur `scene.user` tant qu'elle existe : sans elle, le point
  /// bleu était dessiné à partir du fix brut (~1 Hz) pendant que la caméra,
  /// elle, glissait sur la position lissée. Le marqueur reculait donc
  /// lentement puis rattrapait d'un coup, une fois par seconde — le saccadé
  /// que tout le monde remarque. Ici il suit la même trajectoire continue
  /// que la caméra.
  ({double lat, double lon, double bearing})? _liveUser;

  // Identifiants des sources et couches. Constants : une faute de frappe
  // ici ne produit aucune erreur, juste une couche invisible.
  static const _srcTrack = 'src-track';
  static const _srcAlts = 'src-alts';
  static const _srcRoute = 'src-route';
  static const _srcCongestion = 'src-congestion';
  static const _srcAccuracy = 'src-accuracy';
  static const _srcMarkers = 'src-markers';
  static const _srcCameras = 'src-cameras';
  static const _srcStations = 'src-stations';
  static const _srcUser = 'src-user';
  static const _srcDestination = 'src-destination';

  static const _lyrTrack = 'lyr-track';
  static const _lyrAlts = 'lyr-alts';
  static const _lyrRouteCasing = 'lyr-route-casing';
  static const _lyrRoute = 'lyr-route';
  static const _lyrCongestion = 'lyr-congestion';
  static const _lyrAccuracy = 'lyr-accuracy';
  static const _lyrMarkers = 'lyr-markers';
  static const _lyrCameras = 'lyr-cameras';
  static const _lyrStations = 'lyr-stations';
  static const _lyrUserHalo = 'lyr-user-halo';
  static const _lyrUser = 'lyr-user';
  static const _lyrDestination = 'lyr-destination';

  @override
  void initState() {
    super.initState();
    _loadWatchdog = Timer(_loadTimeout, () {
      if (mounted && !_styleReady) {
        setState(() => _failure = 'Le fond de carte n’est pas arrivé au bout '
            'de ${_loadTimeout.inSeconds} secondes.');
      }
    });
  }

  @override
  void dispose() {
    _loadWatchdog?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(MapLibreSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.navMode != widget.navMode) unawaited(_applyAnchor());
    unawaited(_sync());
  }

  /// Pose le véhicule bas dans l'écran en navigation.
  ///
  /// **C'est la surface qui en décide, pas l'écran.** L'écran peut demander
  /// la navigation avant que la carte n'existe ; l'appel partait alors dans
  /// le vide et le véhicule restait au centre. Ici on l'applique au moment
  /// où le contrôleur est disponible, et à chaque changement de mode.
  ///
  /// Mesuré dans le navigateur : un remplissage haut de P % de la hauteur
  /// place le véhicule à 50 + P/2 % — 0 % le laisse au centre, 50 % le pose
  /// aux trois quarts. La relation est exacte quels que soient le zoom et
  /// l'inclinaison, puisque c'est le moteur qui applique la projection.
  ///
  /// Trois quarts, et pas plus bas : en dessous, le véhicule passe derrière
  /// les commandes et la route visible devant se réduit à rien.
  Future<void> _applyAnchor() async {
    final c = _controller;
    if (c == null || !mounted) return;
    final height = MediaQuery.sizeOf(context).height;
    // **Sans animation, et c'est la clé.** Animé, le décalage lançait un
    // `easeTo` de ~300 ms — que les visées de caméra à 60 Hz interrompaient
    // aussitôt, laissant le remplissage bloqué à une fraction de sa valeur.
    // Résultat : le véhicule restait au milieu de l'écran au lieu de
    // descendre. Appliqué d'un coup, rien ne peut plus le couper.
    //
    // 0,56 place le véhicule à 78 % de la hauteur — bas, pour voir loin
    // devant, mais au-dessus des commandes.
    await c.setPadding(
      top: widget.navMode ? height * 0.56 : 0,
      animated: false,
    );
  }

  Future<void> _onStyleLoaded() async {
    final c = _controller;
    if (c == null) return;

    try {
      await _createLayers(c);
      _styleReady = true;
      // Un rechargement de style (bascule jour/nuit) recrée des sources vides.
      // Le cache dirait « déjà poussé » et `_sync` sauterait tout : on l'oublie
      // pour forcer un nouveau tracé complet.
      _pushed.clear();
      // Un rechargement de style recrée la couche de position avec le chevron
      // par défaut et perd les images enregistrées : on oublie le combo pour
      // que `_sync` réinjecte le marqueur véhicule.
      _lastVehicleKey = null;
      await _styleRoadsForCar(c);
      await _applyAnchor();
      _loadWatchdog?.cancel();
      if (mounted && _failure != null) setState(() => _failure = null);
      await _sync();
      widget.onReady?.call();
    } catch (e, st) {
      developer.log('couches de carte non créées : $e',
          name: 'gps', stackTrace: st);
      if (mounted) setState(() => _failure = '$e');
    }
  }

  /// Dessine le chevron de position, pointe vers le haut (cap 0).
  ///
  /// Généré en mémoire plutôt que livré en asset : une seule forme, aux
  /// couleurs du thème, sans fichier à empaqueter ni à charger. La pointe en
  /// haut est la convention MapLibre — `iconRotate` la fait ensuite tourner
  /// vers le cap réel.
  static Future<Uint8List> _buildChevron() async {
    const size = 72.0;
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);

    // Flèche « cerf-volant » : pointe haute franche, ailerons bas, léger
    // creux au centre — la silhouette qui se lit d'un coup d'œil, celle de
    // toutes les apps de navigation.
    final path = Path()
      ..moveTo(size / 2, size * 0.12)
      ..lineTo(size * 0.82, size * 0.86)
      ..lineTo(size / 2, size * 0.68)
      ..lineTo(size * 0.18, size * 0.86)
      ..close();

    // Halo blanc d'abord, pour rester lisible sur un fond sombre.
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(path, Paint()..color = const Color(0xFF2E5E7E));

    final image = await recorder
        .endRecording()
        .toImage(size.toInt(), size.toInt());
    final bytes = await image.toByteData(format: ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  }

  Future<void> _createLayers(MapLibreMapController c) async {
    final empty = {'type': 'FeatureCollection', 'features': <dynamic>[]};

    await c.addGeoJsonSource(_srcAccuracy, empty);
    await c.addGeoJsonSource(_srcTrack, empty);
    await c.addGeoJsonSource(_srcAlts, empty);
    await c.addGeoJsonSource(_srcRoute, empty);
    await c.addGeoJsonSource(_srcCongestion, empty);
    await c.addGeoJsonSource(_srcMarkers, empty);
    await c.addGeoJsonSource(_srcCameras, empty);
    await c.addGeoJsonSource(_srcStations, empty);
    await c.addGeoJsonSource(_srcUser, empty);
    await c.addGeoJsonSource(_srcDestination, empty);

    // Cercle d'incertitude, dessous tout le reste.
    await c.addFillLayer(
      _srcAccuracy,
      _lyrAccuracy,
      const FillLayerProperties(
        fillColor: '#2E5E7E',
        fillOpacity: 0.15,
      ),
    );

    // Trace enregistrée.
    await c.addLineLayer(
      _srcTrack,
      _lyrTrack,
      const LineLayerProperties(
        lineColor: '#2E5E7E',
        lineWidth: 5,
        lineCap: 'round',
        lineJoin: 'round',
      ),
    );

    // Itinéraires alternatifs, SOUS le trajet actif : gris-vert, pour se
    // distinguer du vert vif de l'actif. Tapables pour changer de trajet.
    await c.addLineLayer(
      _srcAlts,
      _lyrAlts,
      LineLayerProperties(
        // Bleu franc : distinct à la fois du vert vif de l'actif ET du
        // blanc/gris des routes de fond (le gris-vert précédent s'y noyait).
        lineColor: widget.dark ? '#4A6690' : '#3E6BC4',
        lineWidth: 8,
        lineOpacity: 0.95,
        lineCap: 'round',
        lineJoin: 'round',
      ),
    );

    // Itinéraire : deux couches superposées pour obtenir un liseré.
    // `borderStrokeWidth` de flutter_map n'a pas d'équivalent ici.
    //
    // Le liseré change avec le thème : blanc le jour (il détache le tracé du
    // fond clair), mais sombre la nuit — un large liseré blanc autour du vert
    // sur fond noir éblouirait au volant.
    await c.addLineLayer(
      _srcRoute,
      _lyrRouteCasing,
      LineLayerProperties(
        lineColor: widget.dark ? '#0B0F16' : '#FFFFFF',
        lineWidth: 13,
        lineOpacity: 0.9,
        lineCap: 'round',
        lineJoin: 'round',
      ),
    );
    // Vert « fluo » mais tempéré : bien visible sur fond clair comme sombre,
    // sans la clarté agressive d'un vert vif pur. Un seul ton pour les deux
    // thèmes — le liseré, lui, s'adapte.
    await c.addLineLayer(
      _srcRoute,
      _lyrRoute,
      const LineLayerProperties(
        lineColor: '#1BB552',
        lineWidth: 8,
        lineCap: 'round',
        lineJoin: 'round',
      ),
    );

    // Portions encombrées, PAR-DESSUS le tracé (façon Waze). Couleur pilotée
    // par la sévérité lue dans la feature (`sev`), du jaune au rouge foncé ;
    // légèrement plus large que le tracé pour bien le recouvrir.
    await c.addLineLayer(
      _srcCongestion,
      _lyrCongestion,
      const LineLayerProperties(
        lineColor: [
          'match',
          [Expressions.get, 'sev'],
          1, '#F2C94C', // léger — jaune
          2, '#F2994A', // modéré — orange
          3, '#EB5757', // fort — rouge
          4, '#C0392B', // bloqué — rouge foncé
          '#EB5757', // défaut
        ],
        lineWidth: 9,
        lineCap: 'round',
        lineJoin: 'round',
      ),
    );

    // Destination : un cercle creux, distinct du point bleu de position.
    await c.addCircleLayer(
      _srcDestination,
      _lyrDestination,
      const CircleLayerProperties(
        circleRadius: 10,
        circleColor: '#00A0D2',
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 3,
      ),
    );

    // Position : halo blanc puis disque bleu. Deux couches plutôt qu'un
    // contour, pour que le halo reste lisible sur un fond sombre.
    await c.addCircleLayer(
      _srcUser,
      _lyrUserHalo,
      const CircleLayerProperties(
        circleRadius: 14,
        circleColor: '#FFFFFF',
        circleOpacity: 0.85,
      ),
    );
    // Chevron directionnel, orienté vers l'avant. Un rond ne dit pas de quel
    // côté on regarde ; la pointe, si. `iconRotate` lit le cap dans la
    // feature, `iconRotationAlignment: 'map'` la fait tourner avec la carte
    // et non avec l'écran.
    await c.addImage('user-chevron', await _buildChevron());
    await c.addSymbolLayer(
      _srcUser,
      _lyrUser,
      const SymbolLayerProperties(
        iconImage: 'user-chevron',
        // Taille indexée sur le zoom : à pleine échelle en navigation (zoom
        // 17-18) le chevron est à sa taille normale, mais dézoomé il devenait
        // énorme par rapport aux rues. On le rétrécit progressivement.
        iconSize: [
          'interpolate',
          ['linear'],
          ['zoom'],
          10,
          0.45,
          14,
          0.7,
          17,
          1.0,
        ],
        iconRotate: [Expressions.get, 'bearing'],
        iconRotationAlignment: 'map',
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
      ),
    );

    // Radars / zones de danger. Couleur selon l'origine : France officielle en
    // orange, reste du monde (OSM) en violet — pour les distinguer d'un coup
    // d'œil. Distincts du rouge des repères communautaires, et sous eux.
    await c.addCircleLayer(
      _srcCameras,
      _lyrCameras,
      const CircleLayerProperties(
        circleRadius: 7,
        circleColor: '#7C4DFF', // tous les radars en violet
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 2,
      ),
    );

    // Stations-service : petits cercles verts, distincts du violet des radars
    // et du rouge des repères. Tapables pour ouvrir la fiche des prix.
    await c.addCircleLayer(
      _srcStations,
      _lyrStations,
      const CircleLayerProperties(
        circleRadius: 6,
        circleColor: '#1B7F3B',
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 2,
      ),
    );

    // Repères : cercles colorés. Des icônes exigeraient de rastériser et
    // d'enregistrer une image par catégorie, à refaire à chaque
    // rechargement de style ; un cercle suffit et ne peut pas disparaître.
    await c.addCircleLayer(
      _srcMarkers,
      _lyrMarkers,
      const CircleLayerProperties(
        circleRadius: 9,
        circleColor: '#C62828',
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 2.5,
      ),
    );
  }

  /// Pousse au moteur uniquement ce qui a changé.
  ///
  /// Sans cette comparaison, chaque frame réécrirait les quatre sources :
  /// scintillement visible et batterie vidée.
  Future<void> _sync() async {
    final c = _controller;
    if (c == null || !_styleReady) return;

    final scene = widget.scene;
    await _push(c, _srcTrack, trackGeoJson(scene.track));
    await _push(c, _srcAlts, altRoutesGeoJson(scene.alternatives));
    // Radars : on ne re-sérialise que si la liste a vraiment changé (référence).
    final String camsJson;
    if (identical(scene.cameras, _lastCamerasRef) && _lastCamerasJson != null) {
      camsJson = _lastCamerasJson!;
    } else {
      camsJson = camerasGeoJson(scene.cameras);
      _lastCamerasRef = scene.cameras;
      _lastCamerasJson = camsJson;
    }
    await _push(c, _srcCameras, camsJson);
    // Stations : même mémoïsation que les radars (ne re-sérialiser que sur
    // changement réel de la liste).
    final String stnJson;
    if (identical(scene.stations, _lastStationsRef) &&
        _lastStationsJson != null) {
      stnJson = _lastStationsJson!;
    } else {
      stnJson = stationsGeoJson(scene.stations);
      _lastStationsRef = scene.stations;
      _lastStationsJson = stnJson;
    }
    await _push(c, _srcStations, stnJson);
    await _push(c, _srcRoute, routeGeoJson(scene.route));
    // Encombrements : mémoïsés sur l'identité (sections + tracé indexé) pour ne
    // pas re-sérialiser quand rien n'a bougé.
    final String congJson;
    if (identical(scene.congestion, _lastCongestionRef) &&
        identical(scene.route, _lastCongestionRouteRef) &&
        _lastCongestionJson != null) {
      congJson = _lastCongestionJson!;
    } else {
      congJson = congestionGeoJson(scene.route, scene.congestion);
      _lastCongestionRef = scene.congestion;
      _lastCongestionRouteRef = scene.route;
      _lastCongestionJson = congJson;
    }
    await _push(c, _srcCongestion, congJson);
    await _push(c, _srcAccuracy, accuracyGeoJson(scene.user, scene.accuracyM));
    await _push(c, _srcMarkers, markersGeoJson(scene.markers));
    // La position vivante prime : en navigation, le marqueur suit l'estime,
    // pas le fix brut.
    final u = _liveUser;
    await _push(
      c,
      _srcUser,
      u == null
          ? pointGeoJson(scene.user?.lat, scene.user?.lon,
              bearing: scene.user?.headingDeg ?? 0)
          : pointGeoJson(u.lat, u.lon, bearing: u.bearing),
    );
    await _push(
      c,
      _srcDestination,
      pointGeoJson(scene.destination?.lat, scene.destination?.lon),
    );
    await _applyRouteSkin(c);
    await _applyVehicleMarker(c);
  }

  /// Rastérise le véhicule équipé et le pose comme marqueur de position.
  ///
  /// La couche de position est déjà un [SymbolLayer] orienté par `iconRotate`
  /// (cap lu dans la feature) : on ne fait qu'échanger son image pour celle du
  /// véhicule composé. La rotation vers le cap, idle comme en navigation, reste
  /// donc gérée exactement comme pour le chevron.
  ///
  /// Mémoïsé : le PNG n'est régénéré que quand le combo change (jamais par
  /// frame). En cas d'échec (rendu ou `addImage`), on garde le chevron : la
  /// carte ne doit jamais casser pour un marqueur.
  Future<void> _applyVehicleMarker(MapLibreMapController c) async {
    final s = widget.scene;
    final key = [
      s.vehicleStyle,
      s.vehicleWheel,
      s.vehicleWheelColor,
      s.vehicleColorHex,
      s.vehicleUnderglow,
      s.vehicleTopper,
      s.vehicleFlag,
    ].join('|');
    if (key == _lastVehicleKey) return;
    // Posé avant l'await : même en cas d'échec, on ne retente pas le rendu à
    // chaque frame (un nouveau combo relancera, lui, la génération).
    _lastVehicleKey = key;

    try {
      // Voiture avec un vrai modèle 3D : on pose le rendu 3D pré-baké VUE DE
      // DESSUS (orienté nord, tourné au cap). Sinon (moto, exotiques, flèche),
      // on garde le rendu 2D composé.
      final model3d = carKit3dModel(s.vehicleStyle);
      final Uint8List bytes;
      if (model3d != null) {
        final asset =
            'assets/vehicles3d_top/${model3d}_${vehicleColorName(s.vehicleColorHex)}.png';
        final data = await rootBundle.load(asset);
        bytes = data.buffer.asUint8List();
      } else {
        bytes = await renderVehiclePng(
          body: s.vehicleStyle,
          wheel: s.vehicleWheel,
          wheelColorHex: s.vehicleWheelColor,
          colorHex: s.vehicleColorHex,
          underglow: s.vehicleUnderglow,
          topper: s.vehicleTopper,
          flagCountry: s.vehicleFlag,
          pxSize: 128,
        );
      }
      // Nom unique : `addImage` lève si le nom existe déjà.
      final name = 'veh-marker-${_vehImageSeq++}';
      await c.addImage(name, bytes);
      await c.setLayerProperties(
        _lyrUser,
        _RawLayerProps(<String, dynamic>{
          'icon-image': name,
          // Taille indexée sur le zoom, comme le chevron, mais ajustée à
          // l'image carrée (le véhicule remplit presque tout le carré) pour
          // rester à l'échelle des rues en navigation.
          'icon-size': <Object>[
            'interpolate',
            ['linear'],
            ['zoom'],
            10,
            0.28,
            14,
            0.42,
            17,
            0.6,
          ],
        }),
      );
    } catch (e) {
      developer.log('marqueur véhicule indisponible, chevron conservé : $e',
          name: 'gps');
    }
  }

  /// Applique le skin du tracé (couleur + style) à la couche d'itinéraire.
  /// Repeint seulement quand le skin change, via [_RawLayerProps] pour ne pas
  /// réinitialiser les autres propriétés de la couche.
  Future<void> _applyRouteSkin(MapLibreMapController c) async {
    final color = widget.scene.routeColor;
    final style = widget.scene.lineStyle;
    if (color == _lastRouteColor && style == _lastLineStyle) return;
    _lastRouteColor = color;
    _lastLineStyle = style;

    // Un dasharray « plein » (un seul long segment) sert à EFFACER un pointillé
    // précédent : _RawLayerProps n'émet que les clés fournies, donc sans le
    // repasser on garderait les tirets en revenant sur « plein ».
    final props = <String, dynamic>{
      'line-color': color,
      'line-dasharray': style == 'dashed'
          ? <double>[2, 1.5]
          : <double>[1000],
      'line-width': style == 'neon' ? 9.0 : 8.0,
      'line-blur': style == 'neon' ? 3.0 : 0.0,
    };
    try {
      await c.setLayerProperties(_lyrRoute, _RawLayerProps(props));
    } catch (_) {
      // Couche absente le temps d'un rechargement de style : réessayé au
      // prochain _sync (les valeurs mémoïsées forcent la réapplication).
      _lastRouteColor = null;
      _lastLineStyle = null;
    }
  }

  Future<void> _push(
    MapLibreMapController c,
    String source,
    String geoJson,
  ) async {
    if (_pushed[source] == geoJson) return;
    _pushed[source] = geoJson;
    await c.setGeoJsonSource(
      source,
      jsonDecode(geoJson) as Map<String, dynamic>,
    );
  }

  /// Cherche un repère sous le point touché (coordonnées locales à la carte).
  ///
  /// Déclenché par le `Listener` et non par `onMapClick` du moteur : sur le
  /// web, l'événement de clic du moteur ne traverse pas toujours la couche de
  /// gestes de Flutter, et le tap sur un repère restait sans effet. Le
  /// `Listener`, lui, reçoit les pointeurs sur les deux plateformes.
  DateTime _lastHitTest = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _hitTestMarker(Offset local) async {
    final c = _controller;
    if (c == null) return;
    final onMarker = widget.onMarkerTap;
    final onCamera = widget.onCameraTap;
    final onStation = widget.onStationTap;
    final onAlt = widget.onAltRouteTap;
    if (onMarker == null &&
        onCamera == null &&
        onStation == null &&
        onAlt == null) {
      return;
    }

    // Anti-doublon : le `Listener` et `onMapClick` peuvent tomber tous les deux
    // sur un même tap (en natif). On ne traite pas deux fois.
    final now = DateTime.now();
    if (now.difference(_lastHitTest) < const Duration(milliseconds: 400)) {
      return;
    }
    _lastHitTest = now;

    try {
      // Priorité au repère (petite cible). Rectangle de 44 px : le cercle rendu
      // fait 18 px, bien en dessous d'une cible tactile confortable.
      if (onMarker != null) {
        final hits = await c.queryRenderedFeaturesInRect(
          Rect.fromCenter(center: local, width: 44, height: 44),
          [_lyrMarkers],
          null,
        );
        if (hits.isNotEmpty) {
          final id = markerIdOf(hits.first);
          if (id != null) {
            onMarker(id);
            return;
          }
        }
      }

      // Un itinéraire alternatif sous le doigt → changer de trajet. AVANT le
      // radar : en vue d'ensemble on choisit son trajet, et une fiche radar qui
      // s'ouvrait à la place gênait ce choix. Les alternatives ne sont tracées
      // QUE sur le plan d'ensemble : en navigation ce test ne renvoie rien et le
      // radar reprend la priorité.
      if (onAlt != null) {
        final hits = await c.queryRenderedFeaturesInRect(
          Rect.fromCenter(center: local, width: 30, height: 30),
          [_lyrAlts],
          null,
        );
        if (hits.isNotEmpty) {
          final i = altIndexOf(hits.first);
          if (i != null) {
            onAlt(i);
            return;
          }
        }
      }

      // Sinon, un radar sous le doigt → sa fiche.
      if (onCamera != null) {
        final hits = await c.queryRenderedFeaturesInRect(
          Rect.fromCenter(center: local, width: 40, height: 40),
          [_lyrCameras],
          null,
        );
        if (hits.isNotEmpty) {
          final i = cameraIndexOf(hits.first);
          if (i != null) {
            onCamera(i);
            return;
          }
        }
      }

      // Enfin, une station-service sous le doigt → sa fiche des prix.
      if (onStation != null) {
        final hits = await c.queryRenderedFeaturesInRect(
          Rect.fromCenter(center: local, width: 40, height: 40),
          [_lyrStations],
          null,
        );
        if (hits.isNotEmpty) {
          final i = stationIndexOf(hits.first);
          if (i != null) {
            onStation(i);
            return;
          }
        }
      }
    } catch (e) {
      developer.log('interrogation de la carte impossible : $e', name: 'gps');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.scene.user;

    final failure = _failure;
    if (failure != null) return _FailureNotice(message: failure);

    // `Listener` passif : il observe le doigt sans rien consommer, donc la
    // carte continue de recevoir tous ses gestes normalement. Dès qu'un
    // glissement dépasse un petit seuil, on relâche le suivi — immédiatement,
    // sans attendre que la caméra se soit assez éloignée, ce qui ne se produit
    // jamais en navigation où le ticker la recolle sans cesse.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        _activePointers++;
        // Un seul doigt = glissement possible ; deux doigts = pincement pour
        // zoomer, qui ne doit PAS relâcher le suivi (on zoome en restant
        // centré, comme Waze).
        if (_activePointers == 1) {
          _dragOrigin = e.position;
          _dragReleased = false;
        } else {
          _dragOrigin = null;
        }
      },
      onPointerMove: (e) {
        final origin = _dragOrigin;
        if (origin == null || _dragReleased || _activePointers != 1) return;
        // Au-delà d'un petit seuil, c'est un vrai déplacement (pas un tap sur
        // un repère) : on relâche le suivi tout de suite.
        if ((e.position - origin).distance > 12) {
          _dragReleased = true;
          widget.onUserGesture?.call();
        }
      },
      onPointerUp: (e) {
        // Un doigt posé puis relevé sans glissement = un tap : on cherche un
        // repère dessous. Fait ici, et non via `onMapClick` du moteur, parce
        // que ce dernier ne se déclenche pas de façon fiable sur le web.
        final wasTap =
            _activePointers == 1 && _dragOrigin != null && !_dragReleased;
        if (_activePointers > 0) _activePointers--;
        if (_activePointers == 0) _dragOrigin = null;
        if (wasTap) {
          // La requête de repères attend des pixels ÉCRAN. Sur mobile, un
          // pixel logique Flutter vaut `devicePixelRatio` pixels écran (~2,75) :
          // sans conversion, le rectangle de recherche tombait en haut à gauche
          // et ne trouvait jamais le repère. Sur le web, le moteur raisonne en
          // pixels CSS (logiques) : pas de conversion.
          final scaled = kIsWeb
              ? e.localPosition
              : e.localPosition * MediaQuery.of(context).devicePixelRatio;
          // ignore: avoid_print
          unawaited(_hitTestMarker(scaled));
        }
      },
      onPointerCancel: (_) {
        if (_activePointers > 0) _activePointers--;
        if (_activePointers == 0) _dragOrigin = null;
      },
      child: MapLibreMap(
      // Changer d'URL recharge le style : le plugin le détecte dans
      // `didUpdateWidget` et rejoue `onStyleLoadedCallback`, qui recrée nos
      // couches. C'est pourquoi `_onStyleLoaded` vide d'abord le cache de
      // poussée — sinon route et repères, crus « déjà poussés », ne
      // reparaîtraient pas sur le nouveau fond.
      styleString: mapStyleUrl(dark: widget.dark),
      initialCameraPosition: CameraPosition(
        target: user == null
            ? const LatLng(48.8584, 2.2945)
            : LatLng(user.lat, user.lon),
        zoom: 16,
      ),
      // L'inclinaison au doigt reste possible hors navigation : en
      // navigation la caméra la pilote, et les deux se battraient.
      tiltGesturesEnabled: !widget.navMode,
      rotateGesturesEnabled: !widget.navMode,
      compassEnabled: true,
      // Nécessaire pour lire `cameraPosition` : sans lui il reste nul, et on
      // ne pourrait pas comparer la position réelle à celle qu'on a visée.
      trackCameraPosition: true,
      onCameraMove: _onCameraMove,
      // Attribution OSM/OpenFreeMap : le plugin n'offre aucun interrupteur
      // pour la masquer. On la pousse hors écran par une grande marge — le
      // crédit reste présent dans Réglages › À propos, sans encombrer la carte.
      attributionButtonPosition: AttributionButtonPosition.bottomLeft,
      attributionButtonMargins: const Point(-2000, -2000),
      onMapCreated: (c) => _controller = c,
      onStyleLoadedCallback: () => unawaited(_onStyleLoaded()),
      // `onMapCreated` arrive avant que le style ne soit chargé, et
      // l'écran, lui, peut demander la navigation encore plus tôt. Appliquer
      // l'ancrage ici, au moment où la carte existe vraiment, évite l'appel
      // silencieusement perdu qui laissait le véhicule au centre.
      // Deux sources de tap, pour couvrir les deux plateformes : le `Listener`
      // (fiable en natif) et l'événement du moteur (fiable sur le web, où la
      // carte est un « trou » DOM que les pointeurs Flutter ne survolent pas).
      // `_hitTestMarker` dédoublonne si les deux se déclenchent.
      onMapClick: (point, latLng) {
        // ignore: avoid_print
        unawaited(_hitTestMarker(Offset(point.x, point.y)));
      },
      onMapLongClick: (point, latLng) => widget.onLongPress
          ?.call(core.RoutePoint(latLng.latitude, latLng.longitude)),
      onCameraTrackingDismissed: widget.onUserGesture,
      ),
    );
  }

  /// Vise la caméra. Un appel par fix, jamais par frame : chaque appel
  /// traverse le canal de plateforme, et le moteur interpole lui-même.
  /// Pose le marqueur à une position continue, sans passer par un rebuild.
  ///
  /// Appelé par la boucle d'estime, à la fréquence d'affichage. Passe par
  /// [_push] pour tenir le cache à jour : écrire la source directement
  /// laisserait `_pushed` incohérent, et la prochaine synchro à 1 Hz sauterait
  /// la mise à jour en croyant le contenu inchangé — le marqueur se figerait.
  Future<void> showUserAt(double lat, double lon, double bearing) async {
    _liveUser = (lat: lat, lon: lon, bearing: bearing);
    final c = _controller;
    if (c == null || !_styleReady) return;
    await _push(c, _srcUser, pointGeoJson(lat, lon, bearing: bearing));
  }

  /// Habille la carte façon Apple Plans / Waze — sans coloriser les routes.
  ///
  /// Rien n'est supposé : les styles distants (Positron le jour, Dark la nuit)
  /// ont été lus, et le rendu réglé ici a été prouvé au pixel dans un bac à
  /// sable MapLibre (captures jour + nuit) avant d'être porté. Une carte
  /// classique ne colore pas les routes : axes **blancs** à liseré gris,
  /// petites rues claires, fond neutre, eau bleu doux — la hiérarchie se lit
  /// par teinte, largeur et contour.
  ///
  /// Pourquoi au runtime plutôt qu'en éditant le style : on ne peut pas
  /// modifier un style hébergé chez OpenFreeMap. On lit donc le style rendu
  /// (`getStyle`), et pour chaque couche — dont on connaît le **type** réel,
  /// plus aucune devinette par nom — on repeint ce qu'il faut.
  ///
  /// Piège du plugin : `setLayerProperties` **n'ignore pas les nuls**, si bien
  /// qu'un objet typé remettrait à zéro toutes les propriétés qu'on ne fixe
  /// pas (largeur, voire `text-field` d'un label → labels effacés). On passe
  /// donc [_RawLayerProps], qui n'émet QUE les clés voulues, exactement comme
  /// un `setPaintProperty`.
  Future<void> _styleRoadsForCar(MapLibreMapController c) async {
    final dark = widget.dark;

    // --- Palette, prouvée en bac à sable -------------------------------
    final bg = dark ? '#1A1E26' : '#E7EAEE';
    final water = dark ? '#10161F' : '#A9C8EA';
    final building = dark ? '#232833' : null; // le jour, Positron va très bien
    final green = dark ? '#1C2A22' : null;
    final casingColor = dark ? '#2D3846' : '#C3C7CD';
    final innerColor = dark ? '#97A1AF' : '#FFFFFF';
    final minorColor = dark ? '#97A1AF' : '#FFFFFF';
    // Labels illisibles seulement la nuit (gris sombre sur fond sombre) ; le
    // jour, ceux de Positron conviennent — on n'y touche pas.
    final labelText = dark ? '#CBD2DB' : null;
    final labelHalo = dark ? '#0E131B' : null;

    // Largeurs, interpolées sur le zoom, contour toujours plus large que
    // l'intérieur pour garder le liseré. Petites rues relevées d'un cran pour
    // que la rue empruntée se voie sans devenir grasse.
    List<Object> w(double a, double b, double d, double e) => [
          'interpolate',
          ['linear'],
          ['zoom'],
          10,
          a,
          14,
          b,
          17,
          d,
          20,
          e,
        ];
    const minorWidth = <Object>[
      'interpolate',
      ['exponential', 1.5],
      ['zoom'],
      13,
      2.4,
      17,
      8.0,
      20,
      24.0,
    ];
    List<Object> roadWidth(String low, {required bool casing}) {
      if (low.contains('motorway') || low.contains('trunk')) {
        return casing ? w(3.5, 8, 16, 30) : w(2, 5, 11, 22);
      }
      if (low.contains('primary') || low.contains('secondary')) {
        return casing ? w(3, 6.5, 12, 22) : w(1.5, 4, 8, 16);
      }
      return casing ? w(2.5, 5.2, 10, 18) : w(1.2, 3.2, 6.5, 13);
    }

    const drive = [
      'motorway',
      'trunk',
      'primary',
      'secondary',
      'tertiary',
      'minor',
      'street',
      'road',
      'highway',
    ];
    const notDrive = [
      'path',
      'foot',
      'pedestrian',
      'cycle',
      'steps',
      'rail',
      'ferry',
      'construction',
      'bridleway',
    ];
    const greenKeys = ['park', 'wood', 'grass', 'green', 'forest', 'landcover'];

    Future<void> set(String id, Map<String, dynamic> props) async {
      try {
        await c.setLayerProperties(id, _RawLayerProps(props));
      } catch (_) {
        // Une couche peut avoir disparu entre la lecture du style et l'appli.
      }
    }

    try {
      final raw = await c.getStyle();
      if (raw == null) return;
      final layers = (jsonDecode(raw) as Map<String, dynamic>)['layers'] as List;
      for (final l in layers) {
        final layer = l as Map<String, dynamic>;
        final id = layer['id'] as String? ?? '';
        final type = layer['type'] as String? ?? '';
        final low = id.toLowerCase();

        switch (type) {
          case 'background':
            await set(id, {'background-color': bg});
          case 'fill':
            if (low.contains('water')) {
              await set(id, {'fill-color': water});
            } else if (building != null && low.contains('building')) {
              await set(id, {'fill-color': building});
            } else if (green != null && greenKeys.any(low.contains)) {
              await set(id, {'fill-color': green});
            }
          case 'symbol':
            final hasText = (layer['layout']
                    as Map<String, dynamic>?)?['text-field'] !=
                null;
            if (labelText != null && hasText) {
              await set(id, {
                'text-color': labelText,
                'text-halo-color': labelHalo,
                'text-halo-width': 1.3,
              });
            }
          case 'line':
            if (!drive.any(low.contains)) continue;
            if (notDrive.any(low.contains)) continue;
            if (low.contains('casing')) {
              await set(id, {
                'line-color': casingColor,
                'line-width': roadWidth(low, casing: true),
              });
            } else if (low.contains('minor')) {
              await set(id, {'line-color': minorColor, 'line-width': minorWidth});
            } else {
              await set(id, {
                'line-color': innerColor,
                'line-width': roadWidth(low, casing: false),
              });
            }
        }
      }
    } catch (e) {
      developer.log('habillage de la carte impossible : $e', name: 'gps');
    }
  }

  /// Pré-charge les tuiles de l'emprise de l'itinéraire, pour que la carte
  /// reste dessinée hors-ligne (tunnel, zone blanche) et que le modem dorme
  /// ensuite. Natif seulement : sur le web, `downloadOfflineRegion` n'existe
  /// pas — l'erreur est avalée. Sans effet sur un trajet trop grand.
  Future<void> prefetchRoute(List<core.RoutePoint> points) async {
    final b = routeBounds(points);
    if (b == null || !worthPrefetching(b)) {
      developer.log(
        'pré-cache ignoré : itinéraire vide ou trop grand '
        '(${b == null ? 0 : (b.diagonalM / 1000).round()} km)',
        name: 'gps',
      );
      return;
    }
    try {
      await downloadOfflineRegion(
        OfflineRegionDefinition(
          bounds: LatLngBounds(
            southwest: LatLng(b.south, b.west),
            northeast: LatLng(b.north, b.east),
          ),
          mapStyleUrl: mapStyleUrl(dark: widget.dark),
          // Zooms de navigation seulement : pré-charger tous les zooms
          // multiplierait les tuiles sans servir la conduite.
          minZoom: 11,
          maxZoom: 17,
        ),
      );
      developer.log('pré-cache lancé sur ${(b.diagonalM / 1000).round()} km',
          name: 'gps');
    } catch (e) {
      developer.log('pré-cache indisponible : $e', name: 'gps');
    }
  }

  /// Rend le marqueur au fix brut, en sortie de navigation.
  void clearLiveUser() {
    if (_liveUser == null) return;
    _liveUser = null;
    unawaited(_sync());
  }

  Future<void> aimCamera({
    required double lat,
    required double lon,
    required double bearingDeg,
    required double zoom,
    required double tiltDeg,
    Duration duration = const Duration(milliseconds: 900),
    bool instant = false,
  }) async {
    final c = _controller;
    if (c == null || !_styleReady) return;

    // On mémorise la cible pour la comparer à la position réelle : c'est ce
    // qui distingue notre recentrage d'un geste de l'utilisateur.
    _cmdLat = lat;
    _cmdLon = lon;

    final update = CameraUpdate.newCameraPosition(
      CameraPosition(
        target: LatLng(lat, lon),
        zoom: zoom,
        bearing: bearingDeg,
        tilt: tiltDeg,
      ),
    );

    // `instant` pose la caméra sans animation du moteur.
    //
    // C'est ce qu'il faut quand la position poussée est **déjà** lissée.
    // `animateCamera` passe par `flyTo`, qui accélère puis décélère à chaque
    // appel : douze appels par seconde produisent douze accélérations par
    // seconde, soit exactement le tressautement qu'on croyait corriger en
    // interpolant. Une trajectoire continue ne doit pas être réanimée.
    if (instant) {
      // Pose instantanée : la caméra atteint la cible tout de suite, donc
      // aucune fenêtre de suppression — la détection reste vive image par
      // image, ce qui laisse déplacer la carte même en navigation.
      await c.moveCamera(update);
      return;
    }

    // Animation en vol : on suspend la détection le temps que la caméra
    // converge, faute de quoi un recentrage animé passerait pour un geste.
    _selfMoveUntil =
        DateTime.now().add(duration + const Duration(milliseconds: 150));
    await c.animateCamera(update, duration: duration);
  }

  /// Suivi doux hors navigation : recentre la **cible seule**, sans toucher au
  /// zoom ni au cap, et sans animation.
  ///
  /// Corrige une régression : en consultation, on rejouait à chaque fix un
  /// recentrage animé qui (1) réimposait le zoom — impossible de zoomer — et
  /// (2) ouvrait la fenêtre `_selfMoveUntil` qui gelait la détection de geste,
  /// si bien que déplacer la carte la ramenait aussitôt sur la position, sans
  /// même toucher au bouton de recentrage. Un `newLatLng` instantané préserve
  /// le zoom de l'utilisateur et laisse la détection vive image par image :
  /// un glissement relâche enfin le suivi.
  Future<void> followTarget(double lat, double lon) async {
    final c = _controller;
    if (c == null || !_styleReady) return;
    _cmdLat = lat;
    _cmdLon = lon;
    // Vue de consultation : à plat, plein nord, au zoom choisi par
    // l'utilisateur. On réimpose cap et inclinaison à zéro (et pas un simple
    // `newLatLng`, qui les préserverait) : sinon, en sortie de navigation, la
    // carte restait inclinée/tournée — l'animation de remise à plat étant
    // coupée par ce recentrage instantané au premier fix.
    await c.moveCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: LatLng(lat, lon),
          zoom: _lastCamZoom ?? 16,
          bearing: 0,
          tilt: 0,
        ),
      ),
    );
  }

  /// La caméra a bougé : est-ce nous, ou le doigt de l'utilisateur ?
  ///
  /// Pendant une de nos animations, on ne conclut rien. Sinon, on compare la
  /// position réelle à la dernière cible commandée : au-delà d'une cinquantaine
  /// de pixels d'écart, c'est un déplacement à la main, et on relâche le suivi.
  void _onCameraMove(CameraPosition pos) {
    // Toujours mémoriser le zoom réel : le suivi de consultation le réapplique
    // pour préserver ce que l'utilisateur a choisi à la molette/au pincement.
    _lastCamZoom = pos.zoom;
    // Signaler le centre pour charger les radars de la zone regardée — mais
    // JAMAIS en navigation : là, la caméra bouge à 30 Hz (le ticker la vise),
    // ce qui déclenchait des fetches et des rebuilds en rafale = gros lag. En
    // conduite, les radars viennent déjà du couloir du trajet. Hors nav, la
    // caméra ne bouge que sur geste, et l'appelant débounce.
    if (!widget.navMode) {
      widget.onMapMoved
          ?.call(pos.target.latitude, pos.target.longitude, pos.zoom);
    }
    final onGesture = widget.onUserGesture;
    if (onGesture == null) return;
    if (DateTime.now().isBefore(_selfMoveUntil)) return;

    final cmdLat = _cmdLat;
    final cmdLon = _cmdLon;
    if (cmdLat == null || cmdLon == null) return;

    if (cameraMovedByUser(
      commandedLat: cmdLat,
      commandedLon: cmdLon,
      actualLat: pos.target.latitude,
      actualLon: pos.target.longitude,
      zoom: pos.zoom,
    )) {
      onGesture();
    }
  }

  /// Remet la caméra à plat, plein nord, sur place — sans avoir besoin d'une
  /// position.
  ///
  /// En sortie de navigation, si le GPS est momentanément perdu (tunnel, ou
  /// démo à l'arrêt), on n'avait aucune position vers laquelle réviser la
  /// caméra, et l'inclinaison de navigation persistait : la « vue navigation »
  /// semblait ne pas s'effacer. Ici on redresse la caméra là où elle est.
  Future<void> flatten() async {
    final c = _controller;
    if (c == null || !_styleReady) return;
    await c.moveCamera(CameraUpdate.bearingTo(0));
    await c.moveCamera(CameraUpdate.tiltTo(0));
  }

  Future<void> fitBounds(List<core.RoutePoint> points) async {
    final c = _controller;
    if (c == null || points.length < 2) return;

    var minLat = points.first.lat, maxLat = points.first.lat;
    var minLon = points.first.lon, maxLon = points.first.lon;
    for (final p in points) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }

    // À plat et plein nord, TOUJOURS. `newLatLngBounds` ne touche ni au cap ni
    // à l'inclinaison : en venant de la navigation (caméra inclinée, orientée
    // route), le plan d'ensemble restait incliné — la « vue navigation » avait
    // l'air de ne pas s'effacer et cassait l'aperçu. On remet donc cap et
    // inclinaison à zéro d'abord.
    await c.moveCamera(CameraUpdate.bearingTo(0));
    await c.moveCamera(CameraUpdate.tiltTo(0));

    // Marges asymétriques : le panneau « Démarrer » occupe le bas de l'écran et
    // les bandeaux le haut. Sans ces marges, les extrémités du trajet
    // passaient dessous. Généreuses à dessein — mieux vaut un peu plus dézoomé
    // que de tronquer le trajet.
    await c.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLon),
          northeast: LatLng(maxLat, maxLon),
        ),
        left: 48,
        right: 48,
        top: 96,
        bottom: 200,
      ),
    );
  }
}

/// Affiche pourquoi la carte ne s'est pas chargée.
///
/// Un rectangle noir laisse croire à une panne de l'application ; la cause
/// réelle est presque toujours le réseau ou l'absence de WebGL2.
class _FailureNotice extends StatelessWidget {
  const _FailureNotice({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.layers_clear, size: 48, color: scheme.outline),
              const SizedBox(height: 16),
              Text(
                'Fond de carte non chargé',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              Text(
                'Causes habituelles : pas de connexion, ou un navigateur sans '
                'WebGL2. Le reste de l’app fonctionne.',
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

/// Propriétés de couche « brutes » : n'émet que les clés fournies.
///
/// [MapLibreMapController.setLayerProperties] sérialise avec `skipNulls: false`
/// et applique donc TOUTES les propriétés d'un objet typé, y compris les nulles
/// — ce qui réinitialiserait au passage largeur de ligne, `text-field`, etc.
/// En n'exposant que le sous-ensemble voulu, on obtient l'équivalent d'un
/// `setPaintProperty` ciblé, sans effet de bord sur le reste de la couche.
class _RawLayerProps implements LayerProperties {
  const _RawLayerProps(this._json);

  final Map<String, dynamic> _json;

  @override
  Map<String, dynamic> toJson({bool skipNulls = true}) => _json;
}
