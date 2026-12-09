# Patches plateforme

> **Déjà appliqués** dans ce dépôt : `AndroidManifest.xml`, `Info.plist` et
> `ios/Runner/PrivacyInfo.xcprivacy` sont patchés, et `web/sqlite3.wasm` +
> `web/drift_worker.js` sont en place.
>
> Reste **une action manuelle qui exige Xcode** : ajouter
> `PrivacyInfo.xcprivacy` à la cible Runner (Build Phases → Copy Bundle
> Resources). Le fichier existe mais n'est pas embarqué tant que ce n'est pas
> fait — Apple rejette la soumission sans lui.
>
> Ce document reste la référence de ce qui a été changé et pourquoi.

## iOS — `ios/Runner/Info.plist`

À coller dans le `<dict>` racine. Le texte est montré tel quel à
l'utilisateur : une phrase vague fait rejeter la revue App Store.

```xml
<key>NSLocationWhenInUseUsageDescription</key>
<string>Pour afficher ta position sur la carte et enregistrer tes trajets.</string>
```

Ne PAS ajouter `NSLocationAlwaysAndWhenInUseUsageDescription` tant que le
suivi en arrière-plan n'existe pas : réclamer une permission inutilisée est
un motif de rejet.

### Privacy Manifest — `ios/Runner/PrivacyInfo.xcprivacy`

Obligatoire depuis mai 2024. Créer le fichier :

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>NSPrivacyTracking</key>
  <false/>
  <key>NSPrivacyCollectedDataTypes</key>
  <array>
    <dict>
      <key>NSPrivacyCollectedDataType</key>
      <string>NSPrivacyCollectedDataTypePreciseLocation</string>
      <key>NSPrivacyCollectedDataTypeLinked</key>
      <false/>
      <key>NSPrivacyCollectedDataTypeTracking</key>
      <false/>
      <key>NSPrivacyCollectedDataTypePurposes</key>
      <array>
        <string>NSPrivacyCollectedDataTypePurposeAppFunctionality</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
```

Puis dans Xcode : glisser le fichier dans la cible Runner, section
« Copy Bundle Resources ».

## Android — `android/app/src/main/AndroidManifest.xml`

Au-dessus de la balise `<application>` :

```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>
```

`COARSE` seule suffit si l'utilisateur refuse la position précise :
sur Android 12+, il peut n'accorder que l'approximative. L'app continue de
fonctionner, `LocationStatus.lowAccuracy` s'affiche.

Vérifier aussi `android/app/build.gradle` :

```gradle
android {
    compileSdk 34
    defaultConfig {
        minSdk 21          // geolocator
    }
}
```

## Web — `web/index.html`

Rien à ajouter pour la géolocalisation : `navigator.geolocation` est
disponible nativement. Deux contraintes :

1. **HTTPS obligatoire.** Les navigateurs bloquent la géolocalisation sur
   `http://`, sauf sur `localhost`.
2. **drift sur le Web** a besoin de deux fichiers, à télécharger depuis les
   releases de drift et à déposer dans `web/` :
- `sqlite3.wasm`  → `web/sqlite3.wasm`
- `drift_worker.js` → `web/drift_worker.js`

Sans eux, l'app Web démarre mais échoue à ouvrir la base.
Source : https://drift.simonbinder.eu/platforms/web/

## Google Play — Data Safety

Dans la console : déclarer « Position précise », collectée, **non
partagée**, non utilisée pour le suivi publicitaire, stockage local
uniquement, suppression possible par l'utilisateur (l'app fournit le
bouton dans Réglages).
