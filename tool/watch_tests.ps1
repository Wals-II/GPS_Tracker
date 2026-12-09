# Relance `flutter test` a chaque sauvegarde dans lib/ ou test/.
# Flutter n'a pas de --watch natif ; 30 lignes suffisent.
#
#   powershell -ExecutionPolicy Bypass -File tool/watch_tests.ps1

$root = Split-Path -Parent $PSScriptRoot
$last = [datetime]::MinValue

function Invoke-Tests {
    Clear-Host
    Write-Host "=== flutter test  $(Get-Date -Format HH:mm:ss) ===" -ForegroundColor Cyan
    Push-Location $root
    flutter test
    Pop-Location
}

$watcher = New-Object System.IO.FileSystemWatcher
$watcher.Path = $root
$watcher.Filter = '*.dart'
$watcher.IncludeSubdirectories = $true
$watcher.EnableRaisingEvents = $true

Invoke-Tests
Write-Host "Surveillance de $root (Ctrl+C pour arreter)" -ForegroundColor DarkGray

while ($true) {
    $change = $watcher.WaitForChanged([System.IO.WatcherChangeTypes]::All, 1000)
    if ($change.TimedOut) { continue }

    # Le codegen drift reecrit .g.dart : l'ignorer evite une boucle infinie.
    if ($change.Name -like '*.g.dart') { continue }

    # Debounce : un seul Ctrl+S declenche plusieurs evenements.
    if (([datetime]::Now - $last).TotalMilliseconds -lt 300) { continue }
    $last = [datetime]::Now

    Invoke-Tests
}
