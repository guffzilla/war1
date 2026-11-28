param([switch]$BuildGames, [switch]$Release, [switch]$Debug)
if ($Release -and $Debug) { throw 'Choose either -Release or -Debug.' }
$ErrorActionPreference = 'Stop'
$odinCompiler = if ($env:ODIN) { $env:ODIN } else { 'C:\odin\odin.exe' }
if (-not (Test-Path -LiteralPath $odinCompiler -PathType Leaf)) {
    $odinCompiler = (Get-Command odin -ErrorAction Stop).Source
}
if ($BuildGames) {
    & (Join-Path $PSScriptRoot 'build.ps1')
}
Push-Location (Join-Path $PSScriptRoot 'server')
try {
    & go build -trimpath -ldflags '-H=windowsgui' -o (Join-Path $PSScriptRoot 'war1-network.exe') .
    if ($LASTEXITCODE -ne 0) { throw 'Arena account helper build failed.' }
} finally { Pop-Location }
Push-Location $PSScriptRoot
try {
    & $odinCompiler run maintenance/arena_state -- games/warcraft1 games/warcraft2
    if ($LASTEXITCODE -ne 0) { throw 'Game state generation failed.' }
    $arenaOptimization = if ($Debug) { '-o:none' } else { '-o:speed' }
    & $odinCompiler build arena '-out:Warcraft Arena.exe' -subsystem:windows $arenaOptimization
    if ($LASTEXITCODE -ne 0) { throw 'Warcraft Arena launcher build failed.' }
    $sdlRoot = Join-Path (Split-Path -Parent $odinCompiler) 'vendor\sdl3'
    Copy-Item -LiteralPath (Join-Path $sdlRoot 'SDL3.dll') -Destination $PSScriptRoot
    Copy-Item -LiteralPath (Join-Path $sdlRoot 'ttf\SDL3_ttf.dll') -Destination $PSScriptRoot
    foreach ($arenaLibraryGroup in @('image', 'mixer')) {
        Get-ChildItem -LiteralPath (Join-Path $sdlRoot $arenaLibraryGroup) -Filter '*.dll' -File | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination $PSScriptRoot
        }
    }
} finally { Pop-Location }
Write-Host 'Built Warcraft Arena.exe. Both game engines are linked into this executable.'
