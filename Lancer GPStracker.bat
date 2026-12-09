@echo off
REM Lance l'app dans le navigateur, sans rien avoir a taper.
REM Double-clic suffit. Ferme la fenetre noire pour arreter le serveur.
title GPStracker
cd /d "%~dp0"

if not exist "build\web\index.html" (
  echo L'app n'est pas compilee. Compilation en cours, ~1 minute...
  call C:\flutter\bin\flutter.bat build web --release --no-wasm-dry-run
)

echo.
echo   GPStracker sur http://127.0.0.1:5555
echo   Laisse cette fenetre ouverte. Ferme-la pour arreter.
echo.

start "" http://127.0.0.1:5555
cd build\web
python -m http.server 5555 --bind 127.0.0.1
