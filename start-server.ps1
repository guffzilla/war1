param(
    [ValidateSet('LAN', 'Online', 'Auth')][string]$Mode = 'LAN',
    [string]$Listen = '',
    [string]$ServerId = 'local',
    [string]$Name = 'War1 Arena',
    [string]$AuthUrl = 'http://127.0.0.1:4282',
    [string]$DataDir = '',
    [string]$Certificate = '',
    [string]$PrivateKey = '',
    [string]$Advertise = '',
    [string]$Discovery = '',
    [string]$OAuthConfig = '',
    [ValidateSet('warcraft1','warcraft2')][string]$Game = 'warcraft1',
    [switch]$Ranked,
    [switch]$SocialTestPlayers,
    [string]$PublicUrl = ''
)
$ErrorActionPreference = 'Stop'
$serviceExecutable = Join-Path $PSScriptRoot 'dist\war1-service.exe'
if (-not (Test-Path -LiteralPath $serviceExecutable)) { throw 'Run .\build-servers.ps1 first.' }
if ($Mode -eq 'Auth') {
    if (-not $OAuthConfig) { $OAuthConfig = Join-Path $PSScriptRoot 'runtime\auth-oauth.json' }
    if (Test-Path -LiteralPath $OAuthConfig -PathType Leaf) {
        $oauthSettings = Get-Content -LiteralPath $OAuthConfig -Raw | ConvertFrom-Json
        $oauthKeys = @('WRA_AUTH_PUBLIC_URL', 'WRA_GOOGLE_CLIENT_ID', 'WRA_GOOGLE_CLIENT_SECRET', 'WRA_DISCORD_CLIENT_ID', 'WRA_DISCORD_CLIENT_SECRET')
        foreach ($setting in $oauthSettings.PSObject.Properties) {
            if ($setting.Name -notin $oauthKeys -or $setting.Value -isnot [string]) { throw 'OAuth config must contain only supported OAuth string settings. See server/oauth.example.json.' }
            if ($setting.Value) { [Environment]::SetEnvironmentVariable($setting.Name, $setting.Value, 'Process') }
        }
    }
}
if ($Mode -eq 'Auth' -or $Mode -eq 'Online') {
    if (-not $env:WRA_AUTH_SERVICE_KEY) {
        $secretDirectory = Join-Path $PSScriptRoot 'runtime'
        $secretPath = Join-Path $secretDirectory 'auth-service.key'
        New-Item -ItemType Directory -Path $secretDirectory -Force | Out-Null
        if (-not (Test-Path -LiteralPath $secretPath)) {
            $secretBytes = New-Object byte[] 32
            $randomSource = [System.Security.Cryptography.RandomNumberGenerator]::Create()
            try { $randomSource.GetBytes($secretBytes) } finally { $randomSource.Dispose() }
            $secretText = [Convert]::ToBase64String($secretBytes)
            $secretStream = [System.IO.File]::Open($secretPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            try {
                $encodedSecret = [System.Text.Encoding]::UTF8.GetBytes($secretText)
                $secretStream.Write($encodedSecret, 0, $encodedSecret.Length)
            } finally { $secretStream.Dispose() }
        }
        $env:WRA_AUTH_SERVICE_KEY = [System.IO.File]::ReadAllText($secretPath).Trim()
    }
    if (-not $env:WRA_AUTH_SERVICE_KEY -or $env:WRA_AUTH_SERVICE_KEY.Length -lt 32) {
        throw 'Set WRA_AUTH_SERVICE_KEY to the same random secret (at least 32 characters) for Auth and Online services.'
    }
}
$serverArguments = @()
if ($Mode -eq 'Auth') {
    if (-not $Listen) { $Listen = '127.0.0.1:4282' }
    $serverArguments = @('auth', '-listen', $Listen, '-db', (Join-Path $PSScriptRoot 'runtime\accounts.json'))
    if ($SocialTestPlayers) { $serverArguments += '-social-test-players' }
} else {
    if ($SocialTestPlayers) { throw 'Social test players are available only with -Mode Auth.' }
    if (-not $Listen) { $Listen = '127.0.0.1:4283' }
    $arenaWorker = Join-Path $PSScriptRoot 'Warcraft Arena.exe'
    if (-not (Test-Path -LiteralPath $arenaWorker -PathType Leaf)) { throw 'Run .\build-arena.ps1 first.' }
    $serverArguments = @('game', '-listen', $Listen, '-id', $ServerId, '-name', $Name, '-game', $Game, '-worker', $arenaWorker)
    if ($DataDir) { $serverArguments += @('-data-dir', $DataDir) }
    if ($Mode -eq 'Online') { $serverArguments += @('-online', '-auth-url', $AuthUrl) }
    elseif (-not $Certificate) { $serverArguments += '-lan-http' }
    if ($Discovery) { $serverArguments += @('-discovery', $Discovery, '-advertise', $Advertise) }
    if ($Ranked) {
        if ($Mode -ne 'Online' -or -not $PublicUrl) { throw 'Ranked requires -Mode Online and -PublicUrl.' }
        $serverArguments += @('-ranked', '-public-url', $PublicUrl)
    }
}
if ($Certificate) { $serverArguments += @('-tls-cert', $Certificate) }
if ($PrivateKey) { $serverArguments += @('-tls-key', $PrivateKey) }
& $serviceExecutable @serverArguments
if ($LASTEXITCODE -ne 0) { throw "Service stopped with exit code $LASTEXITCODE." }
