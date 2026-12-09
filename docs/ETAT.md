# État du projet

Ce que l'app fait, ce qui est **prouvé**, ce qui manque. À relire avant de
reprendre le travail.

Dernière mise à jour : 11 septembre 2026. **452 tests.**
Dépôt : `https://github.com/Wals-II/GPS_Tracker` (privé).

---

## Mesuré en direct, pas déduit du code

Relevé dans Chrome via le serveur MCP `chrome-devtools`, en lisant l'objet
MapLibre vivant et en projetant la position du véhicule à l'écran.

| Point | Mesure |
|---|---|
| Position du véhicule | **74 % de la hauteur, 50 % de la largeur** |
| Inclinaison réellement appliquée | **55,0°** (plafond moteur : 60) |
| Zoom en ville | **18** |
| Cap | **43°**, suit la route, jamais figé au nord |
| Cadence de visée caméra | **12 par seconde** |
| Console | **0 erreur** (contre 47 avant correctifs) |
| Géocodage réel | « Versailles » → 8 résultats triés par proximité |
| Itinéraire réel | Versailles : 18 km, 57 min |
| Limitation affichée | **30 km/h** sur Quai Jacques Chirac, valeur OSM réelle |
| Couverture des limitations | **26 tronçons sur 31**, Paris → Versailles |
| Voix disponibles sur ce PC | **3**, toutes Microsoft SAPI d'avant 2015 |

La dernière ligne est la réponse complète à « la voix n'est pas humaine » :
le sélecteur cherche les voix neuronales (`neural`, `natural`, `premium`,
`siri`, `fr-fr-x-`) et n'en trouve aucune sur cette machine. Sur Android et
iOS il en trouvera — ce sont les mêmes lignes de code.

---

## Bugs trouvés et corrigés

**1. Registrant de plugins web périmé.** `.flutter-plugins-dependencies`
listait `maplibre_gl_web`, mais le fichier généré sous `.dart_tool/` ne le
contenait pas. Symptôme : `unpkg.com` n'apparaissait **pas une seule fois**
dans `main.dart.js`, aucune requête vers le moteur JS ne partait, carte vide
sans erreur. Correctif : `flutter clean` puis reconstruction. **À refaire
après tout ajout de plugin qui semble ignoré.**

**2. drift sans paramètre `web`.** Exception levée 47 fois dans un `Future`
non attendu, donc invisible : « Démarrer » ne démarrait rien, les repères ne
se posaient pas.

**3. Cap figé au nord au départ.** `_exitNavCamera` remettait `_toBearing = 0`
et le seuil de 1,5 m/s empêchait toute mise à jour à l'arrêt.

**4. Mode démo coupé du réseau.** `FakeGeocodingService` répondait toujours
« aucun résultat » : aucun trajet ne pouvait démarrer en démo.

**5. Mode démo qui mentait.** `speedFactor` valait 3 : le sol défilait trois
fois plus vite que la vitesse affichée, l'heure d'arrivée était fausse
d'autant. Ramené à 1.

**6. Détection de sortie d'itinéraire jamais déclenchée.** `OffRouteDetector`
testait `_strikes == 3` exactement : une position comptée deux fois faisait
passer le compteur de 2 à 4 et le recalcul n'arrivait **jamais**.

**7. Décalage caméra vers l'avant, faux.** Corrigé par le remplissage de
caméra. Détail dans `ARCHITECTURE.md`.

---

## Ce qui reste

### Partage communautaire des repères — **non fait**

La catégorie **Police** existe et fonctionne, mais **en local seulement**.

Nécessite un serveur :

- un service qui reçoit, stocke et redistribue les signalements par zone ;
- un identifiant d'appareil anonyme, pour que confirmer/infirmer ait un sens
  sans compte utilisateur ;
- une décroissance de confiance côté serveur, pas seulement côté client ;
- un mécanisme d'extinction de zone (`POST /blackouts`) ;
- la révision du texte des Réglages qui promet aujourd'hui « aucun serveur,
  aucun compte, aucun partage automatique ».

**Règles de confidentialité déjà inscrites dans le code**, avant tout
serveur : `MarkerKind.shareable` est faux pour stationnement et favori, et la
note libre ne se partage jamais. Il faudra aussi un réglage pour couper le son
des alertes communautaires.

### Autres manques, par ordre de valeur

| Manque | Faisable gratuitement ? | Coût |
|---|---|---|
| Étapes intermédiaires | oui, Valhalla accepte plusieurs points | petit |
| Favoris domicile / travail | oui, extension des repères | petit |
| Recherche le long du trajet | oui, via Overpass | moyen |
| **Suivi en arrière-plan** | oui, service de premier plan Android | gros |
| Voies de circulation (lane guidance) | non par Valhalla | gros |
| **Trafic temps réel** | **non** — aucune source ouverte | — |
| Android Auto / CarPlay | oui mais natif, Flutter ne peint pas dessus | gros |

### Fait depuis la version précédente de ce document

Itinéraires alternatifs choisissables avant départ, sans requête
supplémentaire. Machine à états de zone pour les alertes de repère. Carte
d'alerte avec confirmer et infirmer. Panneaux de direction aux couleurs
nationales. Sorties de rond-point annoncées. Limitations de vitesse.
Décroissance et purge de la confiance des repères. Mode nuit automatique en
trajet. « Puis à droite » pour les manœuvres enchaînées. Heure d'arrivée.
Jauge de vitesse en anneau. Rejet des sauts de position impossibles. Seuil
de sortie de route adaptatif et garde-fou anti-recalcul en boucle. Survie de
l'itinéraire à un échec de recalcul. Arrivée détectée même sans ralentir.

Sur web, le suivi en arrière-plan est **impossible par conception** : la
spécification W3C Geolocation arrête les mises à jour quand le document n'est
plus visible. Donc **web = consultation et préparation, natif =
enregistrement**.

### Défauts connus

- SDK Android non installé (~3 Go) : pas d'APK réel ni de vrai GPS testé ;
- pas de carte sur Windows, Linux, macOS (voir `ARCHITECTURE.md`) ;
- la clé de signature Android est encore celle de debug : à remplacer avant
  toute publication.

### Un défaut qui ne se voyait nulle part

Le manifeste Android ne déclarait pas la permission `INTERNET`. L'app
interroge Valhalla, Photon et OpenFreeMap : sans cette ligne, tout échoue en
build release, et silencieusement — la carte reste grise sans le moindre
message. Jamais remarqué parce que ni le web ni le debug ne l'exigent.

À retenir pour la suite : ce qui ne casse ni en web ni en debug peut casser
en release, et c'est précisément ce qu'aucun test de cette suite ne couvre.

---

## Limite matérielle, pas logicielle

La précision de ±165 m observée sur cette machine n'est pas un défaut de
l'app : le Lenovo IdeaPad 82JU **n'a pas de puce GNSS**, seulement une carte
Wi-Fi Intel AX200. La position vient de la base de points d'accès Wi-Fi. Un
vrai test de précision exige un téléphone.

---

## Relancer le travail

```powershell
$env:PATH = "C:\flutter\bin;$env:PATH"
flutter test                                  # 345 tests
flutter build web --release --no-wasm-dry-run
```

Puis servir `build/web` sur `http://127.0.0.1:5555`.

Pour piloter et **mesurer** l'app dans le navigateur :

```
claude mcp add chrome-devtools --scope user -- npx -y chrome-devtools-mcp@latest
```

Deux astuces qui font gagner beaucoup de temps :

**Flutter web dessine dans un canvas.** L'arbre d'accessibilité est vide tant
qu'on n'a pas cliqué `flt-semantics-placeholder`. Ensuite les boutons
apparaissent dans `take_snapshot` et deviennent cliquables.

**Pour mesurer la caméra**, instrumenter le prototype plutôt que chercher
l'instance :

```js
const P = window.maplibregl.Map.prototype;
for (const n of ['easeTo', 'flyTo', 'jumpTo']) {
  const o = P[n];
  P[n] = function () { window.__live = this; return o.apply(this, arguments); };
}
// puis : __live.getPitch(), __live.getZoom(), __live.getPadding()
// et pour la position du véhicule à l'écran :
//   __live.project(__live.querySourceFeatures('src-user')[0].geometry.coordinates)
```

C'est ce qui a permis de prouver que l'inclinaison était bien appliquée alors
qu'elle semblait absente à l'œil — le lieu de test, le Champ-de-Mars, n'a
aucun immeuble pour trahir le relief.
