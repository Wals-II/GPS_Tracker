@echo off
REM A lancer apres une modification du code, pour regenerer l'app web.
REM Le serveur n'a pas besoin d'etre redemarre : il sert les fichiers
REM du dossier build\web, qui sont remplaces sur place.
title Recompilation GPStracker
cd /d "%~dp0"
call C:\flutter\bin\flutter.bat build web --release --no-wasm-dry-run
echo.
echo Termine. Rafraichis le navigateur avec Ctrl+Maj+R.
pause
