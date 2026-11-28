$ErrorActionPreference = 'Stop'

$decoderPath = Join-Path $PSScriptRoot 'ffmpeg.exe'
if (-not (Test-Path -LiteralPath $decoderPath -PathType Leaf)) {
    & python (Join-Path $PSScriptRoot 'media\install_decoder.py')
    if ($LASTEXITCODE -ne 0) { throw 'Could not stage FFmpeg. Install media/requirements.txt or pass --ffmpeg to media/install_decoder.py.' }
}

# The worker uses the same Odin gameplay code as the desktop client.
& (Join-Path $PSScriptRoot 'build.ps1')
$goCommand = Get-Command go -ErrorAction Stop
$serverOutput = Join-Path $PSScriptRoot 'dist'
New-Item -ItemType Directory -Path $serverOutput -Force | Out-Null
Push-Location (Join-Path $PSScriptRoot 'server')
try {
    & $goCommand.Source build -trimpath -o (Join-Path $serverOutput 'war1-service.exe') .
    if ($LASTEXITCODE -ne 0) { throw "Server build failed with exit code $LASTEXITCODE." }
    & $goCommand.Source build -trimpath -ldflags '-H=windowsgui' -o (Join-Path $PSScriptRoot 'war1-network.exe') .
    if ($LASTEXITCODE -ne 0) { throw "Network helper build failed with exit code $LASTEXITCODE." }
} finally {
    Pop-Location
}
Write-Host 'Built war1arena.exe, war1-network.exe, and dist\war1-service.exe.'
