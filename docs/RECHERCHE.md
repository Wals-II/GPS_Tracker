# Recherche — données techniques

Faits relevés sur les sources (11 septembre 2026). Tables et mesures ; sans
recommandation.

---

## 1. Cartes Flutter — comparatif

`flutter_map` ne fait pas de pitch (issue
[fleaflet/flutter_map#1268](https://github.com/fleaflet/flutter_map/issues/1268),
close « not planned » ; moteur canvas 2D : rotation oui, inclinaison non).

| Paquet | Version | Web | Windows | Licence | Clé API | Pitch 3D |
|---|---|---|---|---|---|---|
| `flutter_map` | 8.3.2 | oui | oui | BSD-3 | non | non |
| `maplibre_gl` | 0.27.1 | oui | non | BSD-3 | non | oui |
| `maplibre` (josxha) | 0.3.6 | oui | oui (WebView) | BSD-3 | non | oui |
| `mapbox_maps_flutter` | 2.30.0 | preview | non | propriétaire | oui | oui |
| `google_maps_flutter` | 2.18.0 | oui | non | BSD-3 | oui | limité |

Tuiles vectorielles sans clé : OpenFreeMap (MIT + ODbL). Alternative :
Protomaps PMTiles auto-hébergé.

Caméra 3D MapLibre — ordre d'appel :

```dart
await controller.updateMyLocationTrackingMode(MyLocationTrackingMode.trackingGps);
await controller.setTrackingCameraOptions(tilt: 45, duration: ...);
```

Tracking actif avant le tilt. Tilt borné 0–60° par les SDK natifs. Un
`animateCamera` classique casse le mode tracking sur Android. `CircleLayer`
MapLibre est en pixels, pas en mètres (cercle de précision = polygone
géodésique + `FillLayer`).

## 2. Routage — paramètres

| Besoin | Valhalla | OSRM | GraphHopper | OpenRouteService |
|---|---|---|---|---|
| Péages | `costing_options.auto.use_tolls` 0–1 | aucun | `custom_model.priority` sur `toll` | `options.avoid_features:["tollways"]` |
| Autoroutes | `use_highways` 0–1 | `exclude=motorway` | `road_class == MOTORWAY` | `avoid_features:["highways"]` |
| Ferries | `use_ferry` 0–1 | `exclude=ferry` | `road_environment == FERRY` | `avoid_features:["ferries"]` |
| Plus court | `costing_options.<c>.shortest: true` | non | `distance_influence` | `preference:"shortest"` |
| Alternatives | `alternates: <int>` | `alternatives=true` | `algorithm:"alternative_route"` | `alternative_routes:{...}` |
| Heure de départ | `date_time:{type,value}` | non | payant | non |

- Trafic temps réel : aucune option gratuite. Valhalla accepte des tuiles
  trafic fournies par l'hôte.
- Valhalla : chaque manœuvre porte `verbal_pre_transition_instruction`,
  `verbal_post_transition_instruction`, `street_names`,
  `bearing_before`/`bearing_after` ; locale `fr-FR` disponible. OSRM ne renvoie
  aucun texte d'instruction.
- Endpoints publics et quotas : Valhalla FOSSGIS 1 req/s ; OSRM démo 1 req/s
  non commercial ; GraphHopper 500 crédits/jour ; ORS 2 000 req/jour, 40 req/min.
- Auto-hébergement : Valhalla sur VPS 8–16 Go ≈ 35 €/mois ; Photon ≈ 25 €/mois.
- Géocodage : Nominatim limite l'autocomplétion côté client (1 req/s) ; Photon
  est conçu pour le search-as-you-type.
- Polylignes : `google_polyline_algorithm` 3.1.0 (BSD-3),
  `decodePolyline(s, accuracyExponent: 6)` pour polyline6.
- Hors-itinéraire : côté client (aucun moteur ne le fait). Projection sur la
  polyligne, seuil 30–50 m ville / 60–80 m autoroute ajusté à `accuracy`,
  N=3 fixes consécutifs, debounce ≥ 10 s.

## 3. Local vs serveur

- Google Maps hors ligne (aide officielle) : pas de transport en commun/vélo/à
  pied, pas de trafic, pas d'alternatives.
- Organic Maps (Apache-2.0) : 100 % des features hors ligne, guidage vocal
  auto/vélo/piéton, recherche hors ligne, sans compte.
- Routage local : pas de moteur pur-Dart. Les paquets pub.dev (`osrm`,
  `routing_client_dart`) sont des clients HTTP. Local = C++ compilé
  ([Rallista/valhalla-mobile](https://github.com/Rallista/valhalla-mobile),
  FFI + build natif, tuiles pré-téléchargées).

## 4. Android Auto et CarPlay

- L'hôte fournit une Surface brute, aucun `MotionEvent` (pas de tactile).
  Mesures publiées : Canvas ≈ 8 fps, `VirtualDisplay` + `Presentation` ≈ 35 fps.
- `google_navigation_flutter` affiche une carte via une classe Kotlin native.
- Découpage : écran voiture en Kotlin (CarAppService + SurfaceCallback +
  MapLibre natif), Flutter garde téléphone/état/base ; base drift partagée.
- Publication : revue manuelle Google (critères NF-1 à NF-7, VC-1) en plus de la
  revue Play ; un refus bloque aussi les mises à jour téléphone. CarPlay :
  entitlement `com.apple.developer.carplay-maps`. `flutter_carplay` 1.6.5 (MIT) :
  templates seulement, pas de rendu de carte.

## 5. Précision de position

| Source | Précision réaliste (68 %) |
|---|---|
| Android/iPhone GNSS ciel dégagé | 3–10 m |
| Rue encaissée | 15–50 m |
| Intérieur (Wi-Fi) | 15–50 m |
| Windows desktop Wi-Fi | 30–300 m |
| Sans Wi-Fi (IP) | 3–50 km |
| Web sur téléphone | 5–20 m |

- Machine de dev (Lenovo IdeaPad 82JU) : pas de puce GNSS, positionnement
  Wi-Fi ; biais systématique non retiré par filtrage (Kalman/map-matching/dead
  reckoning). Récepteur GPS USB/Bluetooth = seul levier matériel.

## 6. Autres données ouvertes

| Donnée | Source | Licence | Dispo |
|---|---|---|---|
| Prix carburants | data.economie.gouv.fr | Licence Ouverte | oui, MAJ 10 min |
| Météo | Open-Meteo | gratuit, sans clé | oui |
| Trafic temps réel | — | — | aucune source libre |
| Incidents communautaires | — | — | nécessite une base d'utilisateurs |
| Fermetures de route | DATEX II / data.gouv.fr | variable | partiel (non vérifié) |
| Radars fixes | data.gouv.fr (Ministère de l'Intérieur) | Licence Ouverte 2.0 | oui, annuel — schéma sans direction ni nom de route |

## 7. Projets open source (références)

| Projet | Licence | À retenir |
|---|---|---|
| Organic Maps | Apache-2.0 | 100 % hors ligne, licence permissive |
| OsmAnd | GPLv3 | navigation offline (GPLv3 contaminant) |
| Trail Sense | MIT | filtres de capteurs (Kalman) portables en Dart |
| GPSLogger | GPL-2.0 | batterie : alarme, fix, relâcher le provider |
| OSRM | BSD-2 | endpoint `/match` = snap-to-road |
| Valhalla | MIT | map-matching, multimodal |
| MapLibre-Android-Auto-Sample | MIT | Kotlin, écran voiture |
| `gpx` (Dart) | Apache-2.0 | GPX en Dart |

Paquets à SDK propriétaire/abandonnés/GPL : `flutter_background_geolocation`
(SDK payant 399 $), `background_locator_fixed` (abandonné 06/2024),
`easy_geofencing` (abandonné), `flutter_map_tile_caching` (GPL-3.0).
Suivi arrière-plan gratuit : `geolocator` (MIT) + `flutter_foreground_task` (MIT).
