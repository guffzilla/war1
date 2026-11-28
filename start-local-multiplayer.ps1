param([switch]$CheckOnly)
$ErrorActionPreference = 'Stop'
$clientPath = Join-Path $PSScriptRoot 'Warcraft Arena.exe'
$helperPath = Join-Path $PSScriptRoot 'war1-network.exe'
foreach ($requiredPath in @($clientPath, $helperPath)) {
    if (-not (Test-Path -LiteralPath $requiredPath -PathType Leaf)) {
        throw 'Build Warcraft Arena first with build-arena.ps1.'
    }
}

# Warm up the persistent, loopback-only service before starting both windows.
# Waiting explicitly is necessary because the network helper is a GUI-subsystem
# executable. Capture its output without opening a command prompt.
$dataPath = Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'wcarena\Warcraft Arena'
$startInfo = [System.Diagnostics.ProcessStartInfo]::new()
$startInfo.FileName = $helperPath
$startInfo.WorkingDirectory = $PSScriptRoot
$startInfo.Arguments = 'local-server -data-dir "' + $dataPath + '"'
$startInfo.UseShellExecute = $false
$startInfo.CreateNoWindow = $true
$startInfo.RedirectStandardOutput = $true
$startInfo.RedirectStandardError = $true
$helper = [System.Diagnostics.Process]::new()
$helper.StartInfo = $startInfo
try {
    [void]$helper.Start()
    $output = $helper.StandardOutput.ReadToEndAsync()
    $errors = $helper.StandardError.ReadToEndAsync()
    if (-not $helper.WaitForExit(20000)) {
        $helper.Kill()
        throw 'Local server startup timed out. Existing service data has been preserved.'
    }
    $resultText = $output.GetAwaiter().GetResult()
    $errorText = $errors.GetAwaiter().GetResult()
    if ($helper.ExitCode -ne 0) { throw "Local server could not start: $errorText" }
    $result = $resultText | ConvertFrom-Json
    if ($result.auth_url -ne 'http://127.0.0.1:4289') { throw 'Unexpected local service address.' }
} finally { $helper.Dispose() }

if ($CheckOnly) {
    Write-Host 'Persistent local multiplayer service is ready on loopback.'
    return
}
# Avoid launching a second pair with the same two player identities.
$existing = @(Get-CimInstance Win32_Process -Filter "Name = 'Warcraft Arena.exe'" | Where-Object {
    $_.ExecutablePath -eq $clientPath -and $_.CommandLine -match '--local-client=[12](?:[\s"]|$)'
})
if ($existing.Count -gt 0) {
    Write-Host 'Local multiplayer clients are already open. Close both before launching a fresh pair.'
    return
}
foreach ($clientNumber in 1, 2) {
    Start-Process -FilePath $clientPath -ArgumentList "--local-client=$clientNumber" -WorkingDirectory $PSScriptRoot -WindowStyle Normal | Out-Null
}
Write-Host 'Opened Client 1 (Player One) and Client 2 (Player Two).'
Write-Host 'Choose the same game in both windows, then Multiplayer > Server. Create Game in one window; select it and Join Game in the other.'
Write-Host 'Set opposing teams, ready both players, and start the match as host.'
