# Architecture — GPS Tracker

Référence technique factuelle. Le détail de reprise (setup Mac/iOS, carte des
fichiers) est dans `docs/REPRISE-MAC-iOS.md`.

Environnement : Flutter 3.44.9 / Dart 3.12.2. `lib/` ~17 000 lignes / 83
fichiers. Tests : 584.

---

## Carte

- Paquet : `maplibre_gl` 0.27.1 (rendu GPU, `tilt` + `bearing`).

| Plateforme | Carte |
|---|---|
| Android, iOS | moteur natif |
| Web | maplibre-gl-js, chargé au runtime depuis unpkg (version figée) |
| Windows, Linux, macOS | pas d'implémentation → `lib/features/map/map_unsupported.dart` |

- Web : le moteur JS n'est pas dans le bundle → réseau requis au premier
  chargement. Chien de garde de 15 s dans `maplibre_surface.dart`.
- Tuiles : OpenFreeMap, sans clé. Styles `positron` (jour) et `dark` (nuit),
  définis dans `lib/core/map_tiles.dart` (`mapStyleUrl`).
- Restyle au runtime : `_styleRoadsForCar` (`maplibre_surface.dart`) lit
  `getStyle()` et repeint par type de couche via `_RawLayerProps` (n'émet que
  les clés voulues ; `setLayerProperties` n'ignore pas les nuls).

---

## Couches

```
lib/
  core/        logique pure : pas de Flutter, pas d'I/O, pas de réseau
  data/        drift (SQLite), dépôts
  location/    sources de position (GPS réel, simulateur)
  routing/     clients HTTP : Valhalla, Photon
  features/    écrans et contrôleurs Riverpod
  providers.dart  point de câblage unique
```

- Règle : une feature n'importe pas une autre feature. Les échanges passent par
  `providers.dart` (ex. `currentRoutePointProvider`, `trackingSpeedProvider`).
- La logique testée vit dans `core/`.

---

## Services externes

Aucun backend. Trois services publics :

| Service | Hôte | Usage |
|---|---|---|
| Valhalla (FOSSGIS) | `valhalla1.openstreetmap.de` | itinéraires + limitations |
| Photon (Komoot) | `photon.komoot.io` | géocodage (exige `User-Agent`) |
| OpenFreeMap | `tiles.openfreemap.org` | tuiles vectorielles |

- Limitations : `trace_attributes` de Valhalla recale la trace et rend le
  `maxspeed` OSM. Rien n'est stocké. `SpeedLimitService` rend `null` s'il n'y a
  pas de `maxspeed`. Cadence bornée par distance et délai (`SpeedLimitPolicy`).
- Couverture mesurée Paris → Versailles (23 km) : 26 tronçons sur 31, 6 sur 6
  en autoroute.

---

## Orientation de la carte

Ordre des sources (`map_screen.dart`, écouteur de `trackingProvider`) :
tracé de l'itinéraire → cap GPS → déplacement entre deux fixes.

- Cap du tracé : `routeBearing()` (`core/route_progress.dart`), visée à 30 m.
- Pas de magnétomètre (absent sur Windows/web ; mesure l'orientation du
  boîtier, pas du véhicule).

---

## Caméra de navigation

- Inclinaison : `_navTiltCity = 55°`, `_navTiltFast = 60°`. Plafond moteur
  `maxPitch = 60` (maplibre-gl-js, Android, iOS).
- Zoom : palier `_navZoomClose = 18.5` sous 55 km/h, `_navZoomFast = 18.0`
  jusqu'à 108 km/h.
- Position du véhicule à l'écran via `setPadding` (remplissage haut) :

| Remplissage haut | Position du véhicule |
|---|---|
| 0 % | 50 % |
| 30 % | 65 % |
| 50 % | 75 % |
| 70 % | 85 % |

- Poussée : estime `core/dead_reckoning.dart`, ticker ~30 Hz, `moveCamera`
  instantané en navigation. Garde-fou anti-immobilité (`_lastPush`).
- Consultation (hors nav) : `followTarget` — `newCameraPosition` instantané,
  cible seule, cap 0 / inclinaison 0, zoom conservé.
- Sortie de nav : `_exitNavCamera` + `surface.flatten()` (cap 0 / inclinaison 0
  même sans position).
- Gestes : `Listener` passif (glissement à un doigt → relâche le suivi ;
  pincement à deux doigts → zoome sans relâcher).
- Plan d'ensemble avant départ : `fitBounds` (à plat, plein nord).

---

## Mode démo

`core/route_simulator.dart` conduit un véhicule fictif sur l'itinéraire calculé.

- Vitesse de croisière déduite des durées Valhalla par manœuvre, bornée
  [2 ; 36] m/s ; accélération 1,8 m/s², freinage 3,0 m/s².
- Ralentissement avant virage (`v² = u² + 2·a·d`, ~4 m/s en manœuvre) ; pas
  250 ms (4 Hz).
- Utilise le vrai géocodeur et le vrai moteur d'itinéraire. Doubles
  (`FakeGeocodingService`, faux routeur) réservés aux tests.
- Câblage : `routeSimulatorProvider` séparé de `locationServiceProvider` ;
  `NavController` lui donne l'itinéraire, `TrackingController.startTrip()` le
  démarre.
- Armable au lancement : `--dart-define=DEMO=true`.

---

## Base de données

drift, `schemaVersion = 4`. Tables : `Trips`, `TrackPoints`, `Markers`,
`Favourites`. `database.g.dart` généré (`build_runner`).

- Web : `driftDatabase` exige le paramètre `web:`. `sqlite3.wasm` et
  `drift_worker.js` sont dans `web/` (URI relatives).

---

## Voix

- `core/voice_cue.dart` : quand annoncer (1 km / 300 m / au virage) et compose
  la phrase.
- `core/speech_text.dart` : rend la phrase dicible (barre oblique, codes de
  route).
- Règles : distance dite = distance réelle arrondie ; côté issu du code de
  manœuvre ; un seul nom de voie.
- `core/maneuver_label.dart` : action au-dessus, voie en dessous (écran).
- Modes son : `core/sound_mode.dart` — `voice`, `chime`, `silent`.

---

## Repères

- `core/marker_kind.dart` : catégories, distances et durées d'alerte propres à
  chacune. Aucune catégorie ne nomme radar, cabine ou contrôle de vitesse.
- `core/marker_confidence.dart` : décroissance exponentielle, demi-vie par
  catégorie (45 min patrouille, 30 j travaux, jamais sortie d'école). Sous un
  quart de confiance, le repère cesse d'alerter.
- `MarkerKind.shareable` : faux pour stationnement et favori. La note libre ne
  se partage pas.
- Tap sur repère : `_hitTestMarker` (`maplibre_surface.dart`), déclenché par le
  `Listener` (coordonnées × `devicePixelRatio` sur natif) et `onMapClick`
  (web), avec anti-doublon.

---

## Valeurs mesurées

- Codes de manœuvre Valhalla rencontrés : 1, 2, 4, 6, 8, 9, 10, 15-21, 23, 24,
  26, 27, 40.
- Paris → Lyon : 142,9 km / 1 h 58 avec péage ; 496 km / 7 h 34 sans péage.
- `maxPitch` maplibre-gl-js par défaut : 60.
- Position véhicule à l'écran : 74 % hauteur, 50 % largeur (remplissage 50 %) ;
  inclinaison 55,0°, zoom 18, cap 43° — lus sur l'objet MapLibre.
- Couverture limitations : 26 tronçons sur 31, Paris → Versailles.
- Seuil de dénivelé : 8 m (bruit crête-à-crête mesuré ~4 m).
