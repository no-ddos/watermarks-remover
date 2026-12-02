#Requires -Version 5.1
<#
.SYNOPSIS
  Manually starts the watermarks-remover HTTP service in the foreground (Ctrl+C stops it).

.DESCRIPTION
  Equivalent to:  py -3 service\scripts\server.py --host 127.0.0.1 --port 8765
  Run it in its own PowerShell window and leave that window open while you use Grok Build.

    powershell -NoProfile -ExecutionPolicy Bypass -File .\start-service.ps1 [-Port 8765]

.NOTES
  ASCII-only on purpose (Windows PowerShell 5.1 reads BOM-less scripts as ANSI).
  If you change the port, run in the Grok Build shell:  $env:WATERMARKS_SERVICE_URL = "http://127.0.0.1:<port>"
#>
[CmdletBinding()]
param(
    [int]$Port = 8765,
    [string]$BindAddress = '127.0.0.1'
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
$env:PYTHONIOENCODING = 'utf-8'

$repoRoot = $PSScriptRoot
$server = Join-Path (Join-Path (Join-Path $repoRoot 'service') 'scripts') 'server.py'
if (-not (Test-Path -LiteralPath $server)) { throw "Not found: $server" }

# Is something already listening on the port?
$busy = $false
$client = New-Object System.Net.Sockets.TcpClient
try {
    $iar = $client.BeginConnect($BindAddress, $Port, $null, $null)
    if ($iar.AsyncWaitHandle.WaitOne(500) -and $client.Connected) { $busy = $true }
}
catch { $busy = $false }
finally { $client.Close() }

if ($busy) {
    $url = "http://${BindAddress}:${Port}/health"
    Write-Host "Port $Port is already in use. Checking $url ..."
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $r = Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 3
        Write-Host "The service is already running: $($r.Content.Trim())"
        exit 0
    }
    catch {
        Write-Host "Port $Port is taken by another program. Use another one, e.g.  .\start-service.ps1 -Port 8766"
        exit 2
    }
    finally { $ErrorActionPreference = $saved }
}

$launcher = Get-Command py -ErrorAction SilentlyContinue
if ($launcher) { $exe = $launcher.Source; $pyArgs = @('-3') }
else {
    $p = Get-Command python -ErrorAction SilentlyContinue
    if (-not $p) { throw "Python not found. Install Python 3.10+ (py launcher)." }
    $exe = $p.Source; $pyArgs = @()
}

Set-Location -LiteralPath $repoRoot
Write-Host "Starting service on http://${BindAddress}:${Port} (Ctrl+C to stop) ..."
& $exe @pyArgs 'service\scripts\server.py' '--host' $BindAddress '--port' $Port
exit $LASTEXITCODE
