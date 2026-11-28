$ErrorActionPreference = 'Stop'

$odinCompiler = if ($env:ODIN) { $env:ODIN } else { 'C:\odin\odin.exe' }
if (-not (Test-Path -LiteralPath $odinCompiler -PathType Leaf)) {
    $odinCommand = Get-Command odin -ErrorAction SilentlyContinue
    if ($odinCommand) {
        $odinCompiler = $odinCommand.Source
    } else {
        throw "Odin compiler not found. Set ODIN to its full path or install odin on PATH."
    }
}

Push-Location $PSScriptRoot
try {
    & $odinCompiler run maintenance/arena_state -- games/warcraft1 games/warcraft2
    if ($LASTEXITCODE -ne 0) { throw 'Game state generation failed.' }
    & $odinCompiler build . -out:war1arena.exe -subsystem:windows -o:none
    if ($LASTEXITCODE -ne 0) { throw "Odin build failed with exit code $LASTEXITCODE." }
} finally {
    Pop-Location
}

Write-Host "Built $PSScriptRoot\war1arena.exe"
