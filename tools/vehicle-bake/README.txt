Bake des véhicules 3D en images (pré-rendu hors-ligne).

Pourquoi : les moteurs 3D Flutter gratuits (flutter_cube, model-viewer) rendent
mal / buguent sur web. On rend donc les modèles Kenney Car Kit (CC0) en PNG une
fois, hors-ligne, et l'app affiche de simples images (stable partout, léger).

Pipeline (Node + Playwright) :
  1. conv.mjs : OBJ+MTL+texture -> GLB avec texture EMBARQUÉE (obj2gltf).
     (les GLB Kenney d'origine référencent la texture en externe -> rendu blanc)
  2. bake.mjs : charge chaque GLB dans <model-viewer> (Playwright/chromium),
     vue 3/4 + ombre, capture en PNG transparent 768x768.
  3. Copier out2/*.png -> assets/vehicles3d_png/ (noms = carKit3dModel()).

Dépendances : npm i playwright @google/model-viewer obj2gltf ; npx playwright install chromium.
