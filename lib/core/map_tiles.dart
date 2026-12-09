/// Source des tuiles et attributions associées.
///
/// Ces constantes vivaient dans `features/map/map_screen.dart`, que
/// `features/trips/` importait — une dépendance `features/` vers `features/`
/// interdite par la règle de couches, et une URL dupliquée dans deux écrans.
library;

/// En-tête `User-Agent` envoyé aux services de la famille OSM.
///
/// Photon répond **403 Forbidden** sans lui : `package:http` n'en envoie
/// aucun par défaut, et les serveurs communautaires refusent le trafic non
/// identifié. Leurs politiques d'usage l'exigent explicitement.
const kHttpUserAgent =
    'gps_tracker/0.1 (+https://github.com/Wals-II/GPS_Tracker)';

// --- Tuiles vectorielles -----------------------------------------------
//
// Le passage au vectoriel n'est pas cosmétique : c'est ce qui rend possible
// la perspective inclinée et les bâtiments en relief. Un fond raster est une
// image plate, on ne peut pas l'incliner sans la rendre illisible.

/// Style vectoriel OpenFreeMap « Liberty ».
///
/// Gratuit, sans clé d'API, sans limite de requêtes, usage commercial
/// autorisé. Contient déjà une couche `building-3d` en `fill-extrusion` :
/// le relief ne demande aucun travail supplémentaire.
const kLibertyStyleUrl = 'https://tiles.openfreemap.org/styles/liberty';

/// Style vectoriel sombre OpenFreeMap « Dark ».
///
/// Même fournisseur, mêmes conditions que Liberty (gratuit, sans clé). Utilisé
/// en navigation de nuit : un fond clair éblouit dans l'habitacle et détruit
/// l'adaptation nocturne de l'œil. Le thème de l'application bascule déjà en
/// sombre la nuit ; sans ce fond assorti, la carte restait le seul rectangle
/// blanc de l'écran.
const kDarkStyleUrl = 'https://tiles.openfreemap.org/styles/dark';

/// Style vectoriel minimaliste « Positron » (gris clair, façon Apple/CARTO).
///
/// **Même fournisseur qu'avant** (tiles.openfreemap.org, gratuit, sans clé) :
/// changer de style ne change pas l'hôte. Le coût de rendu vient de la
/// **complexité du style**, pas du fournisseur — et Positron en a bien moins
/// que Liberty : 79 couches contre 117, et **zéro bâtiment 3D**
/// (`fill-extrusion`) contre un. Donc plus sobre à l'œil ET moins lourd pour
/// le GPU/la batterie. On l'adopte comme fond de jour, à la place de Liberty
/// jugé trop chargé.
const kPositronStyleUrl = 'https://tiles.openfreemap.org/styles/positron';

const kBrightStyleUrl = 'https://tiles.openfreemap.org/styles/bright';

/// Style à charger selon l'éclairage : sombre la nuit, clair minimaliste
/// (Positron) le jour.
///
/// Positron distingue les routes par la **teinte** (majeures plus marquées,
/// dessertes plus claires) sur fond clair — la logique d'Apple Plans et de
/// Waze, et non des routes bariolées. Son seul défaut, des lignes trop fines,
/// est corrigé au runtime en épaississant les couches de route
/// (`_styleRoadsForCar` dans la surface).
String mapStyleUrl({required bool dark}) =>
    dark ? kDarkStyleUrl : kPositronStyleUrl;

