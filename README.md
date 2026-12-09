# GPS Tracker

Suivi GPS multiplateforme : carte, tracking en direct, historique des
trajets, export GPX. Un seul codebase Flutter pour **Android, iOS, Web,
Windows, macOS, Linux**. Aucune donnée ne quitte l'appareil.

État : **compile et passe les tests.** Vérifié sur Flutter 3.44.9 stable /
Dart 3.12.2 — `flutter analyze` sans anomalie, 24 tests verts,
`flutter build web --release` produit un bundle.

## Mise en route

Les dossiers natifs, les permissions et les fichiers WASM de drift sont déjà
en place. Il reste :

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter test
flutter run -d chrome
```

Le codegen est obligatoire avant le premier build : `lib/data/database.g.dart`
n'est pas versionné et sans lui rien ne compile.

## Boucle de développement en direct

Trois terminaux, aucun redémarrage d'app :

| Terminal | Commande | Rôle |
|---|---|---|
| 1 | `flutter run -d chrome` | Hot reload. `r` recharge, `R` redémarre. |
| 2 | `dart run build_runner watch --delete-conflicting-outputs` | Régénère `database.g.dart` au moindre changement de schéma. |
| 3 | `powershell -ExecutionPolicy Bypass -File tool/watch_tests.ps1` | Relance les tests à chaque sauvegarde. |

Si `flutter` n'est pas dans le PATH : `$env:PATH = "C:lutterin;$env:PATH"`.

Avec l'extension VS Code Flutter, le hot reload part tout seul à
l'enregistrement du fichier — rien à taper.

**Tester sans bouger** : Réglages → *Mode démo*. Une trace fictive se rejoue
en boucle, le marqueur se déplace, un trajet s'enregistre vraiment. La bascule
prend effet immédiatement, sans perdre l'écran en cours. Le même
`FakeLocationService` alimente les tests unitaires.

Le hot reload ne conserve l'état que parce que la logique vit dans des
providers Riverpod et que `core/` est purement fonctionnel. Garder cette
séparation, sinon chaque modification imposera un restart complet.

## Itinéraire A vers B

**Bouton loupe** pour chercher une adresse, un lieu ou une ville, ou
**appui long sur la carte** pour poser une destination directement. L'itinéraire se calcule
et s'affiche avec sa distance, sa durée et l'heure d'arrivée estimée.

Options, dans le bouton réglages du panneau — chaque changement recalcule
immédiatement :

- profil : voiture, moto, vélo, à pied
- éviter les péages
- éviter les autoroutes
- éviter les ferries
- le plus court (minimiser la distance plutôt que le temps)

La présence d'un péage ou d'un ferry est signalée **même quand l'utilisateur
n'a pas demandé à les éviter** : le découvrir en route est le pire moment.

### Recherche d'adresse

[Photon](https://photon.komoot.io/) (Komoot). Choisi plutôt que Nominatim pour
une raison dirimante : la politique d'usage de Nominatim **interdit
explicitement** l'autocomplétion côté client. Photon est conçu pour la saisie
au fil de la frappe.

Les résultats sont biaisés vers la position courante : « Mont Blanc » depuis
Paris donne la rue du Mont-Blanc (9e), depuis Chamonix le massif. La saisie est
temporisée de 350 ms pour ne pas marteler un serveur gratuit.

Vérification contre le serveur réel :

```
dart run tool/probe_geocoding.dart
```

### Moteur

[Valhalla](https://valhalla.github.io/valhalla/), via le serveur public
FOSSGIS. Choisi parce que c'est le seul moteur libre qui renvoie des phrases
de guidage **déjà localisées en français** (`verbal_pre_transition_instruction`),
que ses options péage/autoroute/ferry sont natives, et qu'il n'exige aucune
clé d'API.

**Le serveur public est limité à ~1 requête/seconde et interdit l'usage en
production.** Pour publier, auto-héberger Valhalla (VPS 8–16 Go, ~35 €/mois)
et changer `baseUrl` dans `lib/routing/routing_service.dart`.

### Vérification contre le serveur réel

```
dart run tool/probe_routing.dart
```

Interroge le vrai Valhalla avec le code de production et vérifie que la
polyligne décodée est cohérente avec la distance annoncée. Ce n'est pas un
test — il dépend du réseau — mais c'est la seule preuve qu'un faux JSON ne
peut pas donner.

## Tests

```
flutter test
```

82 tests, aucun appareil ni réseau requis :

| Fichier | Couvre |
|---|---|
| `trip_stats_test.dart` | Haversine, filtre de précision, seuil de bruit, division par zéro |
| `gpx_export_test.dart` | Structure GPX 1.1, échappement XML, conversion UTC |
| `location_service_test.dart` | Flux de positions, bouclage, annulation d'abonnement |
| `trip_recording_test.dart` | Chaîne complète : GPS factice → contrôleur → SQLite → historique, cascade de suppression, effacement total, récupération après crash |
| `accuracy_gate_test.dart` | Un fix imprécis n'écrase pas une position fiable, mais reste enregistré |
| `stats_accumulator_test.dart` | Le calcul incrémental est identique au calcul complet, sur 500 traces aléatoires |
| `routing_test.dart` | Construction de la requête Valhalla (péages, autoroutes, profils) et décodage de la réponse |
| `nav_controller_test.dart` | Machine à états de navigation, recalcul sur changement d'option, non-interférence avec l'enregistrement |
| `geocoding_test.dart` | Décodage GeoJSON Photon, ordre lon/lat, reconstitution d'adresse, réponses malformées |

`trip_recording_test.dart` utilise une vraie base SQLite en mémoire
(`NativeDatabase.memory()`), pas un faux dépôt : la cascade
`ON DELETE` et les écritures sont réellement exercées.

## D'où vient la position

L'app ne choisit **pas** sa source. Elle demande
`LocationAccuracy.best` et le système fusionne ce dont il dispose :

| Source | Contexte | Précision typique |
|---|---|---|
| GNSS (GPS, GLONASS, Galileo, BeiDou) | Extérieur dégagé | 3–5 m |
| Positionnement Wi-Fi | Urbain, intérieur | 10–50 m |
| Triangulation cellulaire (2G→5G) | Repli | 100 m – 1 km |
| Capteurs inertiels | Tunnel, souterrain | dérive croissante |

`distanceFilter: 10` fait l'économie de batterie : à l'arrêt, l'OS n'émet
aucun événement, donc aucune écriture en base.

Les points au-delà de ±50 m (`kMaxUsableAccuracyM`) sont écartés du calcul de
distance mais restent stockés — sans ce filtre, un saut GPS ajoute des
kilomètres fictifs à un trajet.

## Périmètre assumé

Ce qui **n'est pas** dans ce MVP, et pourquoi :

- **Suivi en arrière-plan.** `flutter_background_geolocation` est sous
  licence payante, `flutter_foreground_task` est Android seulement. Le suivi
  fonctionne app ouverte. L'ajouter impliquera la permission « toujours », un
  service de premier plan Android, et une justification écrite pour les deux
  stores.
- **Chiffrement de la base.** Demande `sqlcipher_flutter_libs` plus une clé
  gardée dans le Keystore/Keychain. Le MVP livre l'opt-in explicite et
  l'effacement complet réel.
- **Synchronisation serveur.** Rien à synchroniser : l'app est locale, donc
  fonctionne hors-ligne par construction (les tuiles de carte, elles,
  demandent du réseau la première fois).
- **Messagerie satellite.** Apple Emergency SOS et Snapdragon Satellite ne
  sont pas ouverts aux apps tierces. Une vraie couverture satellite passe par
  un boîtier externe (Garmin inReach, Iridium) en Bluetooth — autre projet.
- **Web moins précis.** `navigator.geolocation` donne rarement mieux que
  20–50 m sur desktop, souvent par IP/Wi-Fi. Normal, pas un bug.

## Architecture

```
lib/
  core/        code pur, zéro I/O, zéro Flutter — c'est ce que testent les tests
  data/        drift : schéma + dépôt, seul accès à la base
  location/    source de positions (réelle ou factice) + flux de permission
  features/    un dossier par écran
  providers.dart  câblage Riverpod
```

Règle : `features/` dépend de `data/` et `location/`, qui dépendent de
`core/`. Jamais l'inverse.

## Licence des cartes

Tuiles © contributeurs OpenStreetMap. L'usage du serveur public
`tile.openstreetmap.org` est soumis à leur
[politique d'utilisation](https://operations.osmfoundation.org/policies/tiles/) :
acceptable en développement, à remplacer par un fournisseur de tuiles dédié
avant toute mise en production sérieuse.
