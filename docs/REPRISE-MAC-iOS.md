# Reprise sur Mac + build iOS — GPS Tracker

Document maître de reprise. Écrit pour **une nouvelle instance de Claude (ou un
humain) qui arrive sur un Mac Mini sans contexte**, doit comprendre TOUTE l'app,
la lancer, et la construire/tester sur iOS.

- Le **pourquoi** des choix : `docs/ARCHITECTURE.md`, `docs/RECHERCHE.md`.
- L'**état vérifié** historique : `docs/ETAT.md` (partiellement daté — voir §12).
- La **mise en route générale** : `README.md`.
- Ce document-ci = **reprise Mac + iOS + carte complète du code + pièges
  plateforme** appris à la dure.

Dépôt : `https://github.com/Wals-II/GPS_Tracker.git` (privé).
Environnement de référence : **Flutter 3.44.9 stable / Dart 3.12.2**.
Taille : **83 fichiers Dart / ~17 000 lignes** dans `lib/`, **60 fichiers /
~8 400 lignes** de tests (**584 tests verts**).

---

## 1. Ce qu'est l'app (résumé)

Application de navigation GPS type Waze / Plans / Google Maps, **un seul
codebase Flutter** pour Android, iOS, Web, et (dégradé) desktop. Promesse
centrale : **rien ne quitte l'appareil** (aucun serveur, tout en local).

Fait aujourd'hui : carte vectorielle inclinable, suivi en direct, calcul
d'itinéraire (avec/sans péage), guidage vocal pas-à-pas, guidage de voies,
limitations de vitesse réelles, repères communautaires **locaux** (police,
danger…) avec alerte de proximité, mode nuit calé sur le vrai crépuscule,
historique des trajets + export GPX, favoris Domicile/Travail.

Non fait / différé : **partage** des repères entre utilisateurs (exige un
serveur — décision utilisateur en attente), trafic temps réel (pas de
source gratuite).

---

## 2. Décisions structurantes (le strict nécessaire)

Détail complet dans `docs/ARCHITECTURE.md` et `docs/RECHERCHE.md`. En bref :

- **Carte : `maplibre_gl` 0.27.1**, PAS `flutter_map` (qui ne sait pas incliner
  la caméra — indispensable à une vue de conduite vers l'avant). Rendu GPU,
  `tilt` + `bearing`. Conséquence : carte native sur Android/iOS, `maplibre-gl-js`
  sur Web, **rien sur desktop** (→ `map_unsupported.dart` affiche une explication).
- **Tuiles : OpenFreeMap** (gratuit, sans clé, sans limite). Styles
  `positron` (jour) et `dark` (nuit). Le look Apple/Waze est obtenu **au
  runtime** (voir `_styleRoadsForCar` §9), pas en changeant d'hôte.
- **Itinéraires : Valhalla** (FOSSGIS public, sans clé) — routes, alternatives,
  `has_toll`, `trace_attributes` pour la limitation réelle.
- **Recherche : Photon** (Komoot, sans clé). Exige un `User-Agent` (403 sinon).
- **Persistance : `drift`** (SQLite, marche aussi sur Web via WASM). Codegen
  obligatoire (`database.g.dart` non versionné).
- **État : Riverpod**. Toute la logique métier est **pure** dans `lib/core/`
  (testable sans appareil) ; l'état vit dans les providers (`lib/providers.dart`).

---

## 3. Mettre le Mac Mini en route (de zéro)

Le Mac doit avoir **Flutter + Xcode + CocoaPods**, pas seulement Claude et le
dossier. Étapes, une fois :

```bash
# 1. Xcode (obligatoire pour iOS) — depuis l'App Store, puis :
sudo xcodebuild -license accept
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
xcodebuild -runFirstLaunch

# 2. Homebrew (si absent) : https://brew.sh
# 3. CocoaPods (dépendances iOS natives)
sudo gem install cocoapods            # ou : brew install cocoapods

# 4. Flutter (canal stable) — https://docs.flutter.dev/get-started/install/macos
#    Décompresser puis ajouter au PATH (~/.zshrc) :
export PATH="$HOME/flutter/bin:$PATH"

# 5. Vérifier la chaîne
flutter doctor              # doit cocher Xcode + CocoaPods

# 6. Récupérer le projet (git, pas une copie — garde l'historique)
git clone https://github.com/Wals-II/GPS_Tracker.git
cd GPS_Tracker

# 7. Dépendances + codegen (SANS ça, rien ne compile)
flutter pub get
dart run build_runner build --delete-conflicting-outputs

# 8. Vérifier
flutter analyze
flutter test                # 584 tests attendus
```

> **Copier le dossier au lieu de cloner ?** Possible, mais alors ne PAS copier
> `build/`, `.dart_tool/`, `ios/Pods/` (lourds, régénérés). Un `git clone` est
> plus propre.

### 3bis. Ce qui N'EST PAS dans git — et c'est NORMAL

Le dépôt est **complet** (301 fichiers, `ios/` + `android/` + `web/` versionnés,
`pubspec.lock` versionné, `lib/data/database.g.dart` **versionné**). Les fichiers
ci-dessous manquent volontairement : ils sont **régénérés** par les commandes du
§3 sur le Mac. Ne pas s'inquiéter de leur absence après le clone.

| Absent du repo | Régénéré par | Quand |
|---|---|---|
| `ios/Podfile` | Flutter | 1er `flutter build ios` / `flutter run` iOS |
| `ios/Pods/` | CocoaPods | `pod install` (auto au build) |
| `ios/Flutter/Generated.xcconfig`, `GeneratedPluginRegistrant.*` | Flutter | `flutter pub get` |
| `.dart_tool/`, `build/` | Flutter/Dart | `pub get` / build |
| `database.g.dart` (au cas où) | build_runner | `dart run build_runner build` |

> **Podfile absent = attendu** : il n'a jamais été généré sur la machine Windows
> (pas de toolchain iOS). Flutter en crée un par défaut au premier build iOS sur
> le Mac. Si jamais il manquait : `cd ios && pod init` puis `flutter build ios`.
>
> **Cibles `macos/` et `linux/` absentes** : le projet ne les a pas générées.
> Sans effet sur iOS. Si un jour tu veux l'app **macOS de bureau** (≠ iOS) :
> `flutter create --platforms=macos .` (mais la carte MapLibre n'y est pas
> supportée — voir §13).

---

## 4. Lancer et tester sur iOS

```bash
# Lister les cibles
flutter devices
open -a Simulator            # démarre le simulateur iOS

# Simulateur iOS (gratuit, aucun compte Apple requis)
flutter run -d "iPhone 15"   # nom vu dans `flutter devices`

# Mode démo (position fictive, utile sans bouger / sans vrai GPS)
flutter run -d "iPhone 15" --dart-define=DEMO=true

# Première fois : CocoaPods s'installe automatiquement au build. Si ça coince :
cd ios && pod install --repo-update && cd ..
```

**Sur un iPhone réel** : brancher l'iPhone, l'« approuver », puis dans Xcode
ouvrir `ios/Runner.xcworkspace` → cible Runner → *Signing & Capabilities* →
choisir une *Team* (compte Apple gratuit suffit pour 7 jours ; **Apple Developer
Program 99 €/an** pour une signature durable + TestFlight). Puis
`flutter run -d <id-iphone>`.

**Distribuer sans câble (TestFlight)** : `flutter build ipa`, puis Transporter
ou `xcrun altool`/Xcode Organizer → App Store Connect → TestFlight. Testeurs
internes = pas de revue App Store.

**Tester la voix / le vrai GPS** : le simulateur iOS peut simuler une position
(*Features › Location › Freeway Drive*). La voix (`flutter_tts`) utilise les voix
système iOS (bien meilleures que les voix SAPI de Windows).

---

## 5. Matrice plateformes + PIÈGES web↔natif (LIRE ABSOLUMENT)

C'est ici que « ça marche sur web mais casse sur mobile » se joue. La logique
pure est identique partout ; **les différences sont dans l'interaction carte**.

| Aspect | Web | iOS / Android (natif) |
|---|---|---|
| Carte MapLibre | `maplibre-gl-js` (canvas DOM) | moteur natif |
| `queryRenderedFeaturesInRect` unités | pixels **CSS/logiques** | pixels **écran/physiques** |
| `Listener` Flutter au-dessus de la carte | ne reçoit **pas** les pointeurs (trou DOM) | reçoit les pointeurs |
| `onMapClick` du moteur | fiable | **pas fiable** |
| `myLocationRenderMode`, `setAttributionButtonMargins` | no-op | OK |
| `editGeoJsonSource`, `addImageSource` | `UnimplementedError` (non utilisés) | OK |
| Service premier plan / wakelock / pré-cache offline | no-op | OK (à vérifier appareil) |

**Conséquences concrètes déjà traitées** (voir §10) :

- **Tap sur repère** : passe par DEUX signaux — le `Listener` (natif) **et**
  `onMapClick` (web) — vers `_hitTestMarker`, avec anti-doublon. Et surtout les
  coordonnées sont converties : `kIsWeb ? local : local * devicePixelRatio`
  (le natif veut du physique, ~×2,75). Sans ça, le tap tombait à côté sur mobile.
- **Déplacer la carte en navigation** : détecté par un `Listener` passif (glissement
  à un doigt), car la détection géométrique était trop lente face au ticker 30 Hz.

> **Règle** : toute nouvelle interaction carte doit être pensée web ET natif.
> Ne jamais dépendre uniquement de `onMapClick` (web-seul-fiable) ni uniquement
> d'un `Listener` au-dessus de la carte (natif-seul-fiable).

---

## 6. Architecture en couches (règles à respecter)

```
lib/
  core/        logique PURE, sans I/O, sans Flutter widgets — 100% testée
  data/        drift (SQLite) : tables + repositories
  location/    geolocator + permissions + simulateur démo
  routing/     Valhalla (routes), Photon (recherche), limitations
  features/    UI par domaine : map, nav, markers, trips, settings, onboarding
  providers.dart  HUB Riverpod : le seul point où les features se câblent
  app.dart / main.dart  bootstrap + thème + routes
```

Règles **non négociables** (respectées partout) :

1. **Une feature n'importe JAMAIS une autre feature.** Elles se parlent via des
   providers dans `providers.dart` (ex. `currentRoutePointProvider`,
   `trackingSpeedProvider`). Casser ça crée des cycles.
2. **La logique va dans `core/`, pure et testée**, pas dans les widgets. C'est ce
   qui rend 584 tests possibles sans appareil.
3. **Commentaires en français expliquant le POURQUOI**, pas le quoi.
4. **Aucune donnée inventée** : une limitation, une position, un temps ne sont
   affichés que s'ils viennent d'une vraie source (voir §11).

---

## 7. Carte fichier par fichier (les 83)

### `lib/core/` — logique pure (tout est testé)
- `route.dart` — **types centraux** : `NavRoute`, `RoutePoint`, `RouteOptions`
  (avoidTolls/avoidHighways/profile/alternatives), `Maneuver`, `RouteProfile`.
- `route_progress.dart` — avancement sur l'itinéraire (segment courant, distance).
- `route_bounds.dart` — emprise d'un trajet (`routeBounds`, `worthPrefetching`).
- `route_simulator.dart` — logique du véhicule fictif (mode démo).
- `dead_reckoning.dart` — estime entre deux fixes (`stepEstimate`, `shouldResync`).
- `gps_quality.dart` — confiance du fix selon l'ancienneté (`confidenceFor`).
- `jump_filter.dart` — rejette les sauts GPS aberrants.
- `geo_sample.dart` / `geo_circle.dart` — échantillon GPS ; cercle de précision.
- `camera_pan.dart` — détection d'un geste (`cameraMovedByUser`, `metersPerPixel`).
- `roundabout_geometry.dart` — numéro/direction de sortie de rond-point.
- `maneuver_type.dart` / `maneuver_label.dart` / `then_maneuver.dart` — manœuvres,
  libellés, « puis ».
- `current_road.dart` — nom de la rue actuelle (`currentRoadName`).
- `lane_guidance.dart` — modèle des voies (quelles voies prendre).
- `voice_cue.dart` / `speech_text.dart` — génération + nettoyage des annonces.
- `reroute_cue.dart` — annonce le coût d'un recalcul (seulement s'il coûte).
- `eta.dart` / `format.dart` — heure d'arrivée ; `formatDistance`/`formatDuration`.
- `speed_gauge.dart` / `speed_limit.dart` — compteur (rouge si dépassement) ; modèle.
- `legal_speed.dart` — table de valeurs par défaut par pays, **conservée mais NON utilisée** pour
  l'affichage (voir §11, « 0 supposition »).
- `speed_camera.dart` / `danger_zone_alert.dart` — radars / zones de danger, cadre
  en France : zone de danger (pas de position/distance exacte).
- `marker_kind.dart` / `marker_confidence.dart` / `marker_proximity.dart` —
  catégories ; décroissance de confiance ; proximité (`ProximityWatcher.silence`).
- `sun_times.dart` — lever/coucher réel du soleil (`isNight`) → mode nuit.
- `sound_mode.dart` — enum `SoundMode {voice, chime, silent}`.
- `road_sign_style.dart` — couleurs des panneaux (nationales).
- `trip_stats.dart` / `trip_series.dart` — distance/durée/vitesse (Haversine).
- `gpx_export.dart` — export GPX 1.1. `location_state.dart` — états localisation.
- `place.dart` — lieu (nom + point). `retry_policy.dart` — délais de réessai.

### `lib/data/` — persistance
- `database.dart` — tables **Trips, TrackPoints, Markers, Favourites** ;
  `schemaVersion 4` + migrations `onUpgrade`.
- `database.g.dart` — **généré** (`build_runner`), non versionné.
- `trip_repository.dart` / `marker_repository.dart` (`pruneStale`,
  `alertableMarkers`) / `favourite_repository.dart`.

### `lib/location/`
- `location_service.dart` — `GeolocatorLocationService` (`watch({background})`,
  config premier plan Android / `allowBackgroundLocationUpdates` iOS) +
  `RouteSimulatorLocationService` (démo).
- `permission_flow.dart` — machine à états des permissions.

### `lib/routing/`
- `routing_service.dart` — `ValhallaRoutingService` (routes, alternatives,
  `has_toll`) + `FakeRoutingService` (tests).
- `geocoding_service.dart` — `PhotonGeocodingService`.
- `speed_limit_service.dart` — Valhalla `trace_attributes` ; **null si pas de
  maxspeed réel** (aucune estimation).
- `routing_failure_kind.dart` — enum d'erreurs (offline, serveur, 429…).

### `lib/features/map/`
- `map_screen.dart` — **écran principal** : caméra nav (ticker 30 Hz, suivi,
  zoom/tilt selon vitesse), FABs, barre de recherche, plan d'ensemble, recentrage.
- `maplibre_surface.dart` — **surface MapLibre** : couches (trace, route, repères,
  chevron, destination), thème runtime (`_styleRoadsForCar`), gestes (`Listener`),
  `fitBounds`, `flatten`, `_hitTestMarker`, pré-cache offline.
- `map_controller.dart` — `trackingProvider` (`startTrip`/`stopTrip`, wakelock,
  service premier plan).
- `map_geojson.dart` — sérialisation GeoJSON + `markerIdOf`.
- `location_puck.dart` — chevron utilisateur. `map_unsupported.dart` — desktop.
- `spike_3d_screen.dart` — prototype 3D (spike, hors flux principal).

### `lib/features/nav/`
- `nav_controller.dart` — `navProvider` : `goTo` (+ **choix péage déterministe**
  `_choicesForDeparture`), recalcul de sortie de route, arrivée, `chooseAlternative`.
- `route_panel.dart` — panneau pré-départ (temps/km/ETA/péage + Démarrer + alt-route).
- `route_choice_sheet.dart` — feuille de choix (avec/sans péage, temps+km).
- `next_turn_card.dart` — carte « tourner à » + `CurrentStreetBanner` +
  `DangerZoneBanner`. `lane_guidance_bar.dart` — `LaneStrip` (voies).
- `nav_chrome.dart` — bandeaux nav. `maneuver_icons.dart` — icônes.
- `destination_search.dart` — recherche + favoris. `voice_service.dart` — TTS.
- `speed_limit_controller.dart` / `danger_zone_controller.dart` — providers.

### `lib/features/markers/`
- `marker_controller.dart` — alerte proximité + bip (chime) + confirm/deny.
- `marker_actions.dart` — **fiche repère** (type + « il y a X min » + note + y
  aller/supprimer). `marker_sheet.dart` — pose + `iconForMarker`.
- `markers_screen.dart` — liste.

### `lib/features/trips/`
- `trips_screen.dart` (historique), `trip_detail_screen.dart` (+ export GPX),
  `trip_map.dart`, `route_thumbnail.dart`, `elevation_chart.dart`.

### `lib/features/settings/` + `onboarding/`
- `settings_screen.dart` (opt-in, suppression des données, À propos +
  **attribution OSM**), `voice_picker.dart`, `rationale_screen.dart`.

### Racine
- `main.dart` (bootstrap `ProviderScope`), `app.dart` (MaterialApp, thème
  clair/sombre, routes), `providers.dart` (**hub Riverpod** — tous les providers
  de câblage : location, routing, nav, tracking, sons, thème nuit, favoris…).

---

## 8. Fonctionnalités (liste complète)

Carte vectorielle inclinable · suivi en direct (estime 30 Hz) · thème Apple/Waze
jour+nuit · mode nuit calé sur le vrai crépuscule · calcul d'itinéraire · **choix
avec/sans péage** avant départ (temps+km) · alternatives · **plan d'ensemble
A→B** avant Démarrer · guidage vocal pas-à-pas (3 modes son : voix / bip / muet)
· guidage de voies · numéro de sortie de rond-point · limitations réelles
(compteur rouge si dépassement) · recalcul auto de sortie de route · repères
communautaires **locaux** (police/danger/…) avec alerte de proximité +
confirm/deny · **fiche repère** au tap (type/heure/note) · étapes intermédiaires
· favoris Domicile/Travail · déplacer/zoomer la carte + recentrage (rezoome) ·
historique des trajets + stats + export GPX · pré-cache offline (tunnel).

---

## 9. Le thème carte au runtime (`_styleRoadsForCar`)

Point non évident, souvent retouché. OpenFreeMap est hébergé → **on ne peut pas
éditer le style distant**. On lit donc le style rendu (`getStyle()`) et on
repeint chaque couche selon son **type réel** :

- Jour (Positron) : fond neutre, eau bleu doux, axes **blancs** à liseré gris,
  petites rues élargies. Labels d'origine (lisibles).
- Nuit (Dark) : fond charcoal, immeubles/verts assombris, routes gris clair, et
  surtout **labels de rues relisibles** (texte clair + halo sombre).

Piège du plugin : `setLayerProperties` **n'ignore pas les nuls** → un objet typé
remettrait tout à zéro. D'où `_RawLayerProps` (implémente `LayerProperties`) qui
n'émet QUE les clés voulues, comme un `setPaintProperty`.

---

## 10. Correctifs récents (dernière session)

Tous poussés sur `main`. Utile pour comprendre l'état actuel :

- Thème carte Apple/Waze jour+nuit prouvé au pixel (bac à sable MapLibre).
- Trajet en **vert fluo tempéré** `#1BB552` (liseré blanc jour / sombre nuit).
- **Plan d'ensemble A→B** avant Démarrer (`fitBounds` câblé), toujours à plat.
- Fix **pan/zoom hors trajet** (suivi `followTarget` : cible seule, instantané).
- Fix **pan en navigation** (`Listener` un doigt).
- **Choix avec/sans péage** garanti avant départ (`_choicesForDeparture`).
- **Tap repère** fiable web+natif (deux signaux + `× devicePixelRatio`).
- Vue nav qui **s'accroche** au Démarrer (retry si fix en retard) et **s'efface**
  en sortie (`flatten()` même sans position ; plan d'ensemble redressé).

**Vérifié sur émulateur Android cette session** : thème jour+nuit, tap repère,
recherche+géocodage, route+trajet vert+plan d'ensemble, vue navigation complète.
**Non encore vérifié sur iOS** (pas de Mac dans l'environnement précédent) — c'est
l'objet de cette reprise.

---

## 11. Notes techniques

- **Limitations de vitesse** : viennent d'OSM/Valhalla (`maxspeed`) ; `null` si
  le tronçon n'en a pas — on n'affiche alors rien plutôt qu'une valeur déduite.
- **Radars** : présentés en « zone de danger » en France (500 m urbain / 2 km
  route / 4 km autoroute), point exact ailleurs — voir `LegalProfile`.
- **Attribution OSM/OpenFreeMap** : dans Réglages › À propos.
- **Repères communautaires** : locaux pour l'instant (pas de serveur). Le
  partage entre utilisateurs (#16) reste à faire.

---

## 12. Tests

```bash
flutter test                          # 584 tests
flutter test test/nav_controller_test.dart   # un fichier
flutter analyze                       # 0 anomalie attendue
```

Fichiers clés : `nav_controller_test.dart` (routes, choix péage, recalcul),
`route_alternatives_test.dart`, `route_progress_test.dart`,
`marker_*_test.dart`, `sun_times_test.dart`, `night_map_test.dart`,
`voice_*_test.dart`, `map_screen_widget_test.dart` (écran sans surface carte).

> La carte MapLibre crée une vue de plateforme absente de `flutter_test` :
> `mapSurfaceEnabledProvider` est mis à `false` en test et on vérifie tout ce qui
> entoure la carte. Les comptes de tests dans `docs/ETAT.md`/`ARCHITECTURE.md`
> sont **datés** (345/452) ; la valeur réelle est **584**.

---

## 13. Limites connues / à vérifier sur iOS

- **Service premier plan, background location, wakelock, pré-cache offline** :
  codés avec les bons plugins, **jamais exécutés sur un vrai appareil** dans
  l'environnement précédent (builds web/émulateur). À valider sur iPhone.
- **Chevron utilisateur** : rendu comme un point sur émulateur (l'icône fléchée
  via `addImage` peut ne pas s'afficher partout) — à vérifier iOS.
- **Mode démo + émulateur** : bandeau « GPS éteint » car le service de
  localisation de l'émulateur est coupé ; sans effet sur un vrai tel.
- **Desktop (macOS app, pas iOS)** : pas de carte (MapLibre non supporté) →
  `map_unsupported.dart`. Pour macOS natif, ce serait un autre chantier.

---

## 14. Claude Code sur le Mac

- Installer : `npm i -g @anthropic-ai/claude-code` (ou l'app desktop), puis
  `claude` dans le dossier `GPS_Tracker`.
- **Note importante** : dans l'environnement précédent, le **lancement de
  sous-agents était désactivé** au niveau de l'organisation (« organization has
  disabled Claude subscription access for Claude Code »). Si ça persiste avec ton
  compte, les agents/`workflow` échoueront — travailler en solo. Sinon, RAS.
- Ce document + `docs/ARCHITECTURE.md` + `docs/ETAT.md` suffisent à reprendre
  sans autre contexte.

---

## 15. Checklist première session Mac

1. `flutter doctor` tout vert (Xcode + CocoaPods).
2. `git clone` + `flutter pub get` + `dart run build_runner build --delete-conflicting-outputs`.
3. `flutter test` → 584 verts. `flutter analyze` → 0 anomalie.
4. `open -a Simulator` puis `flutter run -d "iPhone 15" --dart-define=DEMO=true`.
5. Tester le tap repère, la recherche, le calcul d'itinéraire, Démarrer → vue
   nav, Arrêter → retour carte à plat. (Vérifie les pièges du §5/§10 sur iOS.)
6. Pour un iPhone réel : Xcode › Signing (Team), puis `flutter run -d <iphone>`.
