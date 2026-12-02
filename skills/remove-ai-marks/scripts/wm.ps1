<#
.SYNOPSIS
  Thin PowerShell client for the watermarks-remover HTTP service (Grok Build skill helper).

.DESCRIPTION
  Works on Windows PowerShell 5.1 and PowerShell 7. It reads a file, sends it to the
  local service as base64 JSON, and writes the cleaned bytes to disk, so the agent
  never has to build huge curl command lines or touch base64 by hand.

  Run it WITHOUT depending on the execution policy:
    powershell -NoProfile -ExecutionPolicy Bypass -File wm.ps1 <Action> [options]

.PARAMETER Action
  health        GET /health
  capabilities  GET /capabilities (which optional tools the service has)
  inspect       POST /inspect  -Path FILE            (read-only report)
  detect        POST /detect   -Path FILE            (watermark detectors, if configured)
  clean         POST /clean    -Path FILE [-Out FILE] [-InPlace]

.PARAMETER Path
  Input file (any supported format: .txt .md .html .docx .pdf .png .jpg ...).

.PARAMETER Out
  Output file for 'clean'. Default: <name>.cleaned<ext> next to the original.

.PARAMETER InPlace
  Overwrite the original file (only when the user explicitly asked for it).

.PARAMETER OptionsJson
  Extra /clean options as a JSON object string, e.g. '{"strip_all_metadata":true}'.

.PARAMETER WithRewrite
  Let the SERVER run Layer B (needs WATERMARKS_REWRITE_BACKEND on the service).
  Default is Layer A only: the agent does the Layer B rewrite itself.

.NOTES
  Env: WATERMARKS_SERVICE_URL (default http://127.0.0.1:8765),
       WATERMARKS_SERVER_API_KEY (optional bearer token).
  Exit codes: 0 ok, 1 request/input error, 3 service unreachable.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet('health', 'capabilities', 'inspect', 'detect', 'clean')]
    [string]$Action,
    [string]$Path,
    [string]$Out,
    [switch]$InPlace,
    [string]$OptionsJson,
    [switch]$WithRewrite
)

$ErrorActionPreference = 'Stop'

# UTF-8 console output (Cyrillic etc.) on Windows PowerShell 5.1.
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)

$utf8 = New-Object System.Text.UTF8Encoding($false)

function Get-BaseUrl {
    $u = $env:WATERMARKS_SERVICE_URL
    if ([string]::IsNullOrWhiteSpace($u)) { $u = 'http://127.0.0.1:8765' }
    return $u.TrimEnd('/')
}

function Stop-Wm([string]$Message, [int]$Code) {
    [Console]::Error.WriteLine("wm.ps1: $Message")
    exit $Code
}

# Returns the response body as a UTF-8 string. Exits on HTTP/connection errors.
function Invoke-Wm([string]$Method, [string]$Route, [byte[]]$BodyBytes) {
    $uri = (Get-BaseUrl) + $Route
    $headers = @{}
    if (-not [string]::IsNullOrWhiteSpace($env:WATERMARKS_SERVER_API_KEY)) {
        $headers['Authorization'] = 'Bearer ' + $env:WATERMARKS_SERVER_API_KEY
    }
    try {
        if ($null -ne $BodyBytes) {
            $resp = Invoke-WebRequest -UseBasicParsing -Method $Method -Uri $uri -Headers $headers `
                -Body $BodyBytes -ContentType 'application/json; charset=utf-8' -TimeoutSec 900
        }
        else {
            $resp = Invoke-WebRequest -UseBasicParsing -Method $Method -Uri $uri -Headers $headers -TimeoutSec 60
        }
    }
    catch {
        $ex = $_.Exception
        # An HTTP answer (4xx/5xx) carries a Response; "connection refused" / timeout does not.
        if ($null -ne $ex.Response) {
            $detail = $null
            if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $detail = $_.ErrorDetails.Message }
            if (-not $detail) {
                try {
                    $sr = New-Object System.IO.StreamReader($ex.Response.GetResponseStream(), $utf8)
                    $detail = $sr.ReadToEnd()
                }
                catch { }
            }
            if (-not $detail) { $detail = $ex.Message }
            Stop-Wm "service answered with an error: $detail" 1
        }
        Stop-Wm ("service not reachable at $uri ($($ex.Message)). Start it manually from the repo folder: " +
            'py -3 service\scripts\server.py --host 127.0.0.1 --port 8765') 3
    }
    $ms = $resp.RawContentStream
    $ms.Position = 0
    $bytes = New-Object byte[] ([int]$ms.Length)
    [void]$ms.Read($bytes, 0, $bytes.Length)
    return $utf8.GetString($bytes)
}

function Get-InputFile {
    if ([string]::IsNullOrWhiteSpace($Path)) { Stop-Wm "-Path is required for '$Action'" 1 }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { Stop-Wm "file not found: $Path" 1 }
    return (Resolve-Path -LiteralPath $Path).Path
}

function New-RequestBody([string]$FullPath, [string]$OptionsObjectJson) {
    $bytes = [System.IO.File]::ReadAllBytes($FullPath)
    $ext = [System.IO.Path]::GetExtension($FullPath)
    # Send a neutral ASCII name: the service routes by extension, never needs the real name.
    $name = 'input' + $ext
    $b64 = [Convert]::ToBase64String($bytes)
    $nameJson = ConvertTo-Json -InputObject $name -Compress
    $json = '{"file":"' + $b64 + '","name":' + $nameJson
    if ($OptionsObjectJson) { $json += ',"options":' + $OptionsObjectJson }
    $json += '}'
    return $utf8.GetBytes($json)
}

function Write-JsonPretty([string]$JsonText) {
    try {
        $obj = $JsonText | ConvertFrom-Json
        ConvertTo-Json -InputObject $obj -Depth 10
    }
    catch {
        Write-Output $JsonText
    }
}

switch ($Action) {
    'health' {
        Write-Output (Invoke-Wm 'GET' '/health' $null)
    }
    'capabilities' {
        Write-JsonPretty (Invoke-Wm 'GET' '/capabilities' $null)
    }
    'inspect' {
        $full = Get-InputFile
        Write-JsonPretty (Invoke-Wm 'POST' '/inspect' (New-RequestBody $full $null))
    }
    'detect' {
        $full = Get-InputFile
        Write-JsonPretty (Invoke-Wm 'POST' '/detect' (New-RequestBody $full $null))
    }
    'clean' {
        $full = Get-InputFile

        $opts = @{}
        if ($OptionsJson) {
            try { $parsed = $OptionsJson | ConvertFrom-Json } catch { Stop-Wm "-OptionsJson is not valid JSON: $($_.Exception.Message)" 1 }
            foreach ($p in $parsed.PSObject.Properties) { $opts[$p.Name] = $p.Value }
        }
        if (-not $WithRewrite) { $opts['skip_layer_b'] = $true }
        $optJson = ConvertTo-Json -InputObject $opts -Compress

        $raw = Invoke-Wm 'POST' '/clean' (New-RequestBody $full $optJson)

        # The cleaned file is a (possibly huge) base64 string. Cut it out with a regex
        # instead of parsing megabytes of JSON, then parse the small remainder (the report).
        $m = [regex]::Match($raw, '"cleaned"\s*:\s*"([A-Za-z0-9+/=]*)"')
        if (-not $m.Success) { Stop-Wm "service reply has no 'cleaned' field: $raw" 1 }
        $cleanedBytes = [Convert]::FromBase64String($m.Groups[1].Value)
        $metaText = $raw.Substring(0, $m.Index) + '"cleaned_omitted": true' + $raw.Substring($m.Index + $m.Length)
        $meta = $metaText | ConvertFrom-Json

        if ($InPlace) {
            $dest = $full
        }
        elseif ($Out) {
            $dest = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
        }
        else {
            $dir = [System.IO.Path]::GetDirectoryName($full)
            $base = [System.IO.Path]::GetFileNameWithoutExtension($full)
            $ext = [System.IO.Path]::GetExtension($full)
            $dest = [System.IO.Path]::Combine($dir, $base + '.cleaned' + $ext)
        }
        $bytesIn = (Get-Item -LiteralPath $full).Length
        [System.IO.File]::WriteAllBytes($dest, $cleanedBytes)

        $summary = [ordered]@{
            ok        = $meta.ok
            kind      = $meta.kind
            input     = $full
            output    = $dest
            bytes_in  = $bytesIn
            bytes_out = $cleanedBytes.Length
            report    = $meta.report
        }
        ConvertTo-Json -InputObject $summary -Depth 10
    }
}
