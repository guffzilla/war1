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

& (Join-Path $PSScriptRoot 'build-arena.ps1')
if ($LASTEXITCODE -ne 0) { throw "Build step failed with exit code $LASTEXITCODE." }
if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'ffmpeg.exe') -PathType Leaf)) {
    & python (Join-Path $PSScriptRoot 'media\install_decoder.py')
    if ($LASTEXITCODE -ne 0) { throw 'Could not stage FFmpeg.' }
}
& python (Join-Path $PSScriptRoot 'maintenance\stage_preparation.py')
if ($LASTEXITCODE -ne 0) { throw 'Could not stage the offline content preparation runtime.' }

$odinRoot = Split-Path -Parent (Resolve-Path -LiteralPath $odinCompiler)
$sdlRoot = Join-Path $odinRoot 'vendor\sdl3'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$distRoot = Join-Path $PSScriptRoot 'dist'
$packageName = "warcraft-arena-$stamp"
$packageDir = Join-Path $distRoot $packageName
$archivePath = Join-Path $distRoot "$packageName.zip"

if (-not (Test-Path -LiteralPath $sdlRoot -PathType Container)) {
    throw "SDL3 runtime files were not found under $sdlRoot. Install the Odin SDL3 vendor package."
}

$runtimeFiles = @(
    @{ Source = (Join-Path $sdlRoot 'SDL3.dll'); Name = 'SDL3.dll' },
    @{ Source = (Join-Path $sdlRoot 'image\SDL3_image.dll'); Name = 'SDL3_image.dll' },
    @{ Source = (Join-Path $sdlRoot 'image\libavif-16.dll'); Name = 'libavif-16.dll' },
    @{ Source = (Join-Path $sdlRoot 'image\libpng16-16.dll'); Name = 'libpng16-16.dll' },
    @{ Source = (Join-Path $sdlRoot 'image\libtiff-6.dll'); Name = 'libtiff-6.dll' },
    @{ Source = (Join-Path $sdlRoot 'image\libwebp-7.dll'); Name = 'libwebp-7.dll' },
    @{ Source = (Join-Path $sdlRoot 'image\libwebpdemux-2.dll'); Name = 'libwebpdemux-2.dll' },
    @{ Source = (Join-Path $sdlRoot 'image\libwebpmux-3.dll'); Name = 'libwebpmux-3.dll' },
    @{ Source = (Join-Path $sdlRoot 'mixer\SDL3_mixer.dll'); Name = 'SDL3_mixer.dll' },
    @{ Source = (Join-Path $sdlRoot 'ttf\SDL3_ttf.dll'); Name = 'SDL3_ttf.dll' }
)

foreach ($file in $runtimeFiles) {
    if (-not (Test-Path -LiteralPath $file.Source -PathType Leaf)) {
        throw "Required runtime file is missing: $($file.Source)"
    }
}

if (Test-Path -LiteralPath $packageDir) { throw 'The staging directory already exists. Run packaging again with a new timestamp.' }
New-Item -ItemType Directory -Path $packageDir | Out-Null
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Warcraft Arena.exe') -Destination $packageDir
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'war1-network.exe') -Destination $packageDir
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'ffmpeg.exe') -Destination $packageDir
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'server\THIRD_PARTY_NOTICES.txt') -Destination (Join-Path $packageDir 'ACCOUNT-HELPER-NOTICES.txt')
$decoderNotices = Join-Path $packageDir 'THIRD_PARTY_NOTICES\FFmpeg'
New-Item -ItemType Directory -Path $decoderNotices -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'media\ffmpeg-notices\LICENSE.txt') -Destination $decoderNotices
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'media\ffmpeg-notices\BUILD.txt') -Destination $decoderNotices
foreach ($file in $runtimeFiles) {
    Copy-Item -LiteralPath $file.Source -Destination (Join-Path $packageDir $file.Name)
}

$licenseGroups = @(
    @{ Name = 'SDL3'; Path = $sdlRoot },
    @{ Name = 'SDL3_image'; Path = (Join-Path $sdlRoot 'image') },
    @{ Name = 'SDL3_mixer'; Path = (Join-Path $sdlRoot 'mixer') },
    @{ Name = 'SDL3_ttf'; Path = (Join-Path $sdlRoot 'ttf') }
)
foreach ($group in $licenseGroups) {
    $noticeDir = Join-Path $packageDir (Join-Path 'THIRD_PARTY_NOTICES' $group.Name)
    New-Item -ItemType Directory -Path $noticeDir -Force | Out-Null
    Get-ChildItem -LiteralPath $group.Path -Filter 'LICENSE*.txt' -File | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination $noticeDir
    }
}

# Stage only named runtime files and notices. Never recursively copy the repo,
# the user's installed game, runtime secrets, or extracted/converted content.
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'deployment\INSTALL-GAME-DATA.txt') -Destination $packageDir
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'SOURCE-PROVENANCE.md') -Destination $packageDir
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'content\remastered-profile.json') -Destination (Join-Path $packageDir 'CONTENT-COMPATIBILITY.json')
$rankAssets = Join-Path $packageDir 'assets\ranks'
New-Item -ItemType Directory -Path $rankAssets -Force | Out-Null
foreach ($rank in @('bronze', 'silver', 'gold', 'platinum', 'diamond', 'master', 'grandmaster')) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "assets\ranks\$rank.png") -Destination $rankAssets
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'assets\ranks\ATTRIBUTION.md') -Destination $rankAssets
$tournamentAssets = Join-Path $packageDir 'assets\tournaments'
New-Item -ItemType Directory -Path $tournamentAssets -Force | Out-Null
foreach ($medal in @('goldcup', 'silvercup', 'bronzecup')) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "assets\tournaments\$medal.png") -Destination $tournamentAssets
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'assets\tournaments\ATTRIBUTION.md') -Destination $tournamentAssets

$rankNames = @('bronze', 'silver', 'gold', 'platinum', 'diamond', 'master', 'grandmaster')
$rankAllowlist = @($rankNames | ForEach-Object { "assets/ranks/$_.png" })
$medalNames = @('goldcup', 'silvercup', 'bronzecup')
$medalAllowlist = @($medalNames | ForEach-Object { "assets/tournaments/$_.png" })
$preparationAllowlist = @('prepare_units.py', 'prepare_terrain.py', 'inspect_data.py')
$preparationDir = Join-Path $packageDir 'preparation\warcraft2'
New-Item -ItemType Directory -Path $preparationDir -Force | Out-Null
foreach ($script in $preparationAllowlist) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot "preparation\warcraft2\$script") -Destination $preparationDir
}
$pythonSource = Join-Path $PSScriptRoot 'runtime-python'
$pythonManifest = Get-Content -LiteralPath (Join-Path $pythonSource 'RUNTIME-MANIFEST.json') -Raw | ConvertFrom-Json
$pythonAllowlist = @('runtime-python/RUNTIME-MANIFEST.json')
foreach ($file in $pythonManifest.files) {
    $source = [IO.Path]::GetFullPath((Join-Path $pythonSource $file.path))
    if (-not $source.StartsWith($pythonSource + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe preparation runtime manifest path.' }
    if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant() -ne $file.sha256) { throw "Preparation runtime hash mismatch: $($file.path)" }
    $target = Join-Path $packageDir "runtime-python\$($file.path)"
    New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
    Copy-Item -LiteralPath $source -Destination $target
    $pythonAllowlist += "runtime-python/$($file.path)"
}
Copy-Item -LiteralPath (Join-Path $pythonSource 'RUNTIME-MANIFEST.json') -Destination (Join-Path $packageDir 'runtime-python')
$allowedFiles = @('Warcraft Arena.exe', 'war1-network.exe', 'ffmpeg.exe', 'ACCOUNT-HELPER-NOTICES.txt', 'THIRD_PARTY_NOTICES/FFmpeg/LICENSE.txt', 'THIRD_PARTY_NOTICES/FFmpeg/BUILD.txt', 'INSTALL-GAME-DATA.txt', 'SOURCE-PROVENANCE.md', 'CONTENT-COMPATIBILITY.json') + @($runtimeFiles | ForEach-Object { $_.Name }) + @('assets/ranks/ATTRIBUTION.md', 'assets/tournaments/ATTRIBUTION.md') + $rankAllowlist + $medalAllowlist + $pythonAllowlist + @($preparationAllowlist | ForEach-Object { "preparation/warcraft2/$_" })
$manifestFiles = @(Get-ChildItem -LiteralPath $packageDir -File -Recurse | ForEach-Object {
    $relative = [IO.Path]::GetRelativePath($packageDir, $_.FullName).Replace('\', '/')
    if ($relative -notin $allowedFiles -and $relative -notmatch '^THIRD_PARTY_NOTICES/(SDL3|SDL3_image|SDL3_mixer|SDL3_ttf)/LICENSE[^/]*\.txt$') {
        throw "Unexpected file in engine-only package: $relative"
    }
    [ordered]@{ path = $relative; bytes = $_.Length; sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
})
$profile = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'content\remastered-profile.json') -Raw | ConvertFrom-Json
[ordered]@{
    schema = 1
    package = $packageName
    kind = 'development-engine-only'
    games = @('warcraft1', 'warcraft2')
    contentProfile = $profile.id
    simulationID = $profile.simulation_id
    ownershipVerified = $false
    publicReleaseClearance = 'not established; see SOURCE-PROVENANCE.md'
    files = $manifestFiles
} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $packageDir 'PACKAGE-MANIFEST.json') -Encoding UTF8

Compress-Archive -Path (Join-Path $packageDir '*') -DestinationPath $archivePath
Write-Host "Deployment folder: $packageDir"
Write-Host "Deployment archive: $archivePath"
