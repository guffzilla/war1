param([switch]$Installed)
$ErrorActionPreference = 'Stop'
$taskRoot = Split-Path -Parent $PSScriptRoot
$odin = if ($env:ODIN) { $env:ODIN } else { 'C:\odin\odin.exe' }
Push-Location $taskRoot
try {
    New-Item -ItemType Directory -Path (Join-Path $taskRoot 'analysis') -Force | Out-Null
    & $odin check arena
    if ($LASTEXITCODE -ne 0) { throw 'Arena type check failed.' }
    foreach ($module in @('arena', 'games/warcraft1', 'games/warcraft2', 'shared/maps', 'shared/editor', 'shared/hotkeys', 'shared/feedback', 'shared/process', 'shared/transition', 'shared/cursors', 'maintenance/network_buffers')) {
        & $odin test $module '-out:analysis/source-check.exe' '-define:ODIN_TEST_THREADS=1'
        if ($LASTEXITCODE -ne 0) { throw "Odin tests failed: $module" }
    }
    & python -m unittest discover -s maintenance -p test_run_parity.py
    if ($LASTEXITCODE -ne 0) { throw 'Fixture streaming tests failed.' }
    Push-Location server
    try {
        & go vet ./...
        if ($LASTEXITCODE -ne 0) { throw 'Go vet failed.' }
        & go test ./... -count=1 -timeout=1200s
        if ($LASTEXITCODE -ne 0) { throw 'Go tests failed.' }
    } finally { Pop-Location }
    if ($Installed) {
        if (-not $env:WAR1ARENA_DATA) { throw 'Set WAR1ARENA_DATA to run installed W1 checks.' }
        & python maintenance/run_parity.py --data-dir $env:WAR1ARENA_DATA
        if ($LASTEXITCODE -ne 0) { throw 'Full native interaction matrix failed.' }
    }
} finally { Pop-Location }
