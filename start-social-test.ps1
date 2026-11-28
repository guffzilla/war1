param([switch]$CheckOnly)
$ErrorActionPreference = 'Stop'
$servicePath = Join-Path $PSScriptRoot 'dist\war1-service.exe'
$clientPath = Join-Path $PSScriptRoot 'Warcraft Arena.exe'
if (-not (Test-Path -LiteralPath $servicePath -PathType Leaf) -or -not (Test-Path -LiteralPath $clientPath -PathType Leaf)) {
    throw 'Build the launcher and services first with build-arena.ps1 and build-servers.ps1.'
}

# Use a fresh local database and ephemeral secret; test accounts never touch
# the real account database or a public service.
$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
$listener.Start()
try { $port = $listener.LocalEndpoint.Port } finally { $listener.Stop() }
$testDir = Join-Path ([System.IO.Path]::GetTempPath()) ('WarcraftArenaSocialTest-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testDir | Out-Null
$dbPath = Join-Path $testDir 'accounts.json'
$secret = New-Object byte[] 32
$random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
try { $random.GetBytes($secret) } finally { $random.Dispose() }
$env:WRA_AUTH_SERVICE_KEY = [Convert]::ToBase64String($secret)
$env:WRA_AUTH_URL = "http://127.0.0.1:$port"
$env:WRA_SERVER_URL = $env:WRA_AUTH_URL
$env:WRA_SOCIAL_TEST = '1'
foreach ($key in @('WRA_GOOGLE_CLIENT_ID','WRA_GOOGLE_CLIENT_SECRET','WRA_DISCORD_CLIENT_ID','WRA_DISCORD_CLIENT_SECRET','WRA_AUTH_PUBLIC_URL')) {
    [Environment]::SetEnvironmentVariable($key, $null, 'Process')
}
$service = $null
try {
    $serviceArgs = @('auth', '-listen', "127.0.0.1:$port", '-db', ('"' + $dbPath + '"'), '-social-test-players')
    $service = Start-Process -FilePath $servicePath -ArgumentList $serviceArgs -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -PassThru
    $ready = $false
    for ($attempt = 0; $attempt -lt 50; $attempt++) {
        if ($service.HasExited) { throw 'The local test service stopped during startup.' }
        try {
            $health = Invoke-RestMethod -Uri "$env:WRA_AUTH_URL/health" -TimeoutSec 1
            if ($health.service -eq 'auth') { $ready = $true; break }
        } catch { Start-Sleep -Milliseconds 100 }
    }
    if (-not $ready) { throw 'The local test service did not become ready.' }
    if ($CheckOnly) {
        $demo = Invoke-RestMethod -Method Post -Uri "$env:WRA_AUTH_URL/v1/guest" -ContentType 'application/json' -Body '{"name":"Script Test"}' -TimeoutSec 3
        $room = Invoke-RestMethod -Uri "$env:WRA_AUTH_URL/v1/social/room?after=0" -Headers @{ Authorization = "Bearer $($demo.token)" } -TimeoutSec 3
        if (@($room.players | Where-Object { $_.test }).Count -ne 3) { throw 'The test room did not return three simulated players.' }
        Write-Host 'Local social test service and placeholder players are ready.'
        return
    }
    $client = Start-Process -FilePath $clientPath -WorkingDirectory $PSScriptRoot -WindowStyle Normal -PassThru
    $client.WaitForExit()
} finally {
    if ($null -ne $service -and -not $service.HasExited) { Stop-Process -Id $service.Id -Force }
    foreach ($file in @('accounts.json','accounts.json.ladder.json','accounts.json.social.json','accounts.json.devices.json')) {
        $path = Join-Path $testDir $file
        if (Test-Path -LiteralPath $path -PathType Leaf) { Remove-Item -LiteralPath $path -Force }
    }
    # The directory was created by this script. Remove it only if empty.
    if (Test-Path -LiteralPath $testDir -PathType Container) { Remove-Item -LiteralPath $testDir -Force -ErrorAction SilentlyContinue }
}
