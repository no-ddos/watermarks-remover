#Requires -Version 5.1
<#
.SYNOPSIS
  Installs the remove-ai-marks skill into Grok Build (Windows PowerShell 5.1 or 7).

.DESCRIPTION
  * checks Python 3.10+ (py -3, then python / python3)
  * copies skills\remove-ai-marks into %USERPROFILE%\.grok\skills\remove-ai-marks
    (an existing copy is moved to %USERPROFILE%\.grok\skills-backup\, never deleted)
  * installs optional linter packages with pip --user (skip with -NoDeps; failure is not fatal)
  * does NOT start the service and does NOT register autostart: start it by hand
    (see the printed command or start-service.ps1)

  Run (works even with the default Restricted execution policy):
    powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1

.PARAMETER NoDeps
  Skip installing the optional linter packages (razdel, pymorphy3, pymorphy3-dicts-ru; pure Python,
  pip --user). Without them the humanizer linter runs in lite mode (no score).

.PARAMETER SkillsDir
  Target skills folder. Default: %USERPROFILE%\.grok\skills
  For a single project use e.g. -SkillsDir C:\proj\.grok\skills

.NOTES
  This file is ASCII-only on purpose: Windows PowerShell 5.1 reads BOM-less scripts as ANSI.
#>
[CmdletBinding()]
param(
    [string]$SkillsDir,
    [switch]$NoDeps
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

function Get-UserHome {
    if ($env:USERPROFILE) { return $env:USERPROFILE }
    return $HOME
}

function Find-Python {
    # Returns @{ Exe = ...; Args = ...; Version = 'x.y.z' } for the first interpreter that is >= 3.10.
    $candidates = @(
        @('py', '-3'),
        @('python'),
        @('python3')
    )
    $probe = "import sys; print('%d.%d.%d' % sys.version_info[:3]); sys.exit(0 if sys.version_info >= (3, 10) else 1)"
    $tooOld = $null
    foreach ($c in $candidates) {
        $cmd = Get-Command $c[0] -ErrorAction SilentlyContinue
        if (-not $cmd) { continue }
        $pyArgs = @()
        if ($c.Count -gt 1) { $pyArgs = @($c[1..($c.Count - 1)]) }
        $saved = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'   # native stderr must not abort the script on PS 5.1
        try {
            $out = & $cmd.Source @pyArgs -c $probe 2>&1
            $code = $LASTEXITCODE
        }
        catch { $code = 1; $out = $null }
        finally { $ErrorActionPreference = $saved }
        $ver = [string]($out | Select-Object -First 1)
        if ($code -eq 0) {
            return @{ Exe = $cmd.Source; Args = $pyArgs; Version = $ver.Trim() }
        }
        if ($ver -match '^\d+\.\d+') { $tooOld = $ver.Trim() }
    }
    if ($tooOld) { throw "Python $tooOld found, but 3.10 or newer is required. List installed versions with: py -0p" }
    throw "Python 3.10+ not found. Install Python 3.11 from python.org (tick 'py launcher') and re-run."
}

$userHome = Get-UserHome
if ([string]::IsNullOrWhiteSpace($SkillsDir)) {
    $SkillsDir = Join-Path (Join-Path $userHome '.grok') 'skills'
}

$repoRoot = $PSScriptRoot
$src = Join-Path (Join-Path $repoRoot 'skills') 'remove-ai-marks'
$server = Join-Path (Join-Path (Join-Path $repoRoot 'service') 'scripts') 'server.py'

Write-Host '== remove-ai-marks installer for Grok Build =='

if (-not (Test-Path -LiteralPath (Join-Path $src 'SKILL.md'))) { throw "Skill source not found: $src (run the script from the repo folder)" }
if (-not (Test-Path -LiteralPath $server)) { throw "Service not found: $server (is this a full clone of the repo?)" }

# 1. Python
$py = Find-Python
Write-Host ("[ok] Python {0} ({1})" -f $py.Version, $py.Exe)

# 2. Copy the skill (backup first)
$dest = Join-Path $SkillsDir 'remove-ai-marks'
New-Item -ItemType Directory -Force -Path $SkillsDir | Out-Null
if (Test-Path -LiteralPath $dest) {
    $backupRoot = Join-Path (Split-Path -Parent $SkillsDir) 'skills-backup'
    New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = Join-Path $backupRoot ('remove-ai-marks-' + $stamp)
    Move-Item -LiteralPath $dest -Destination $backup
    Write-Host "[ok] old copy moved to $backup"
}
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Copy-Item -Path (Join-Path $src '*') -Destination $dest -Recurse -Force

foreach ($rel in @(
        'SKILL.md',
        (Join-Path 'scripts' 'wm.ps1'),
        (Join-Path 'references' 'ethics.md'),
        (Join-Path 'humanizer' 'RULES.md'),
        (Join-Path (Join-Path 'humanizer' 'scripts') 'lint.py'),
        (Join-Path (Join-Path 'humanizer' 'references') 'patterns.md'),
        (Join-Path (Join-Path (Join-Path 'humanizer' 'scripts') 'humanizer_metrics') 'markers.py'))) {
    if (-not (Test-Path -LiteralPath (Join-Path $dest $rel))) { throw "Install check failed, missing: $rel" }
}
Write-Host "[ok] skill installed: $dest"

# 2b. Optional linter packages (full mode: score, rhythm, fact lock). Not fatal.
if (-not $NoDeps) {
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $py.Exe @($py.Args) -m pip install --user --quiet razdel pymorphy3 pymorphy3-dicts-ru 2>&1 | Out-Null
        $depsOk = ($LASTEXITCODE -eq 0)
    } catch { $depsOk = $false }
    $ErrorActionPreference = $prevEap
    if ($depsOk) {
        Write-Host '[ok] linter packages installed (full mode)'
    } else {
        Write-Host '[warn] could not install razdel/pymorphy3: linter will run in lite mode. Retry: py -3 -m pip install --user razdel pymorphy3 pymorphy3-dicts-ru'
    }
}

# 3. Warnings
if (-not (Get-Command grok -ErrorAction SilentlyContinue)) {
    Write-Host "[warn] 'grok' is not on PATH in this shell. Open a new terminal or check the Grok Build install."
}
foreach ($other in @(
        (Join-Path (Join-Path (Join-Path $userHome '.claude') 'skills') 'remove-ai-marks'),
        (Join-Path (Join-Path (Join-Path $userHome '.cursor') 'skills') 'remove-ai-marks'),
        (Join-Path (Join-Path (Join-Path $userHome '.agents') 'skills') 'remove-ai-marks'))) {
    if (Test-Path -LiteralPath $other) {
        Write-Host "[warn] another copy exists: $other (Grok also scans it; remove it to avoid duplicates)"
    }
}

# 4. Next steps (the service is started by hand, nothing is autostarted)
Write-Host ''
Write-Host 'NEXT STEPS'
Write-Host '1) Start the service in a SEPARATE PowerShell window (leave it open):'
Write-Host ("     cd `"{0}`"" -f $repoRoot)
Write-Host '     py -3 service\scripts\server.py --host 127.0.0.1 --port 8765'
Write-Host '   or:  powershell -NoProfile -ExecutionPolicy Bypass -File .\start-service.ps1'
Write-Host '2) Check it:   curl.exe -s http://127.0.0.1:8765/health      (curl.exe, not curl!)'
Write-Host '3) Restart Grok Build (or open a new session), then run:   grok inspect'
Write-Host '   remove-ai-marks must be listed as a user skill.'
Write-Host '4) In the Grok Build chat:   /remove-ai-marks   and paste text or give a file path.'
