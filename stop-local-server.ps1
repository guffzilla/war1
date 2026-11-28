param()
$ErrorActionPreference = 'Stop'
$localData = Join-Path ([Environment]::GetFolderPath('ApplicationData')) 'wcarena\Warcraft Arena\LocalServer'
$localRoot = [IO.Path]::GetFullPath($localData).TrimEnd('\') + '\'
$connection = Get-NetTCPConnection -LocalPort 4289 -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if ($null -eq $connection) { Write-Host 'The local Arena server is not running.'; return }
$running = Get-CimInstance Win32_Process -Filter "ProcessId=$($connection.OwningProcess)"
if ($null -eq $running -or -not $running.ExecutablePath) { throw 'Could not verify the local server process.' }
$executable = [IO.Path]::GetFullPath($running.ExecutablePath)
if (-not $executable.StartsWith($localRoot,[StringComparison]::OrdinalIgnoreCase) -or
    -not ([IO.Path]::GetFileName($executable) -like 'service-*.exe') -or
    $running.CommandLine -notmatch '(?:^|\s)-local-dev(?:\s|$)') {
    throw 'Port 4289 belongs to another process; it was not stopped.'
}
Stop-Process -Id $running.ProcessId -Force
Write-Host 'Stopped the local Arena server. It will start again when Arena launches.'
