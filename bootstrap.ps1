<#
.SYNOPSIS
Prepares this machine: checks tools, creates or clones the config folder and registers the REAPER actions.
.PARAMETER ConfigRepo
URL of an existing private config repository to clone into config/. Without it, config/ is created from the examples.
.PARAMETER Sync
Opens the config sync when setup is done.
.EXAMPLE
.\bootstrap.ps1 -ConfigRepo https://github.com/your-user/my-reaper-config -Sync
#>
param(
    [string]$ConfigRepo,
    [switch]$Sync
)
$ErrorActionPreference = 'Stop'

$configDir = Join-Path $PSScriptRoot 'config'
$examplesDir = Join-Path $PSScriptRoot 'examples'
$scriptsDir = Split-Path $PSScriptRoot -Parent
$reaperRoot = Split-Path $scriptsDir -Parent

function Test-Tool([string]$Name) {
    [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Assert-Requirement {
    $missing = @('git', 'git-lfs') | Where-Object { -not (Test-Tool $_) }
    if ($missing) { throw "Missing required tools: $($missing -join ', '). See the README for download links." }
    if (-not (Test-Tool 'gh')) {
        Write-Host '[WARNING] GitHub CLI (gh) was not found. It is only needed to add new projects.'
    }

    $isReaper = (Test-Path (Join-Path $reaperRoot 'reaper.ini')) -or (Test-Path (Join-Path $reaperRoot 'reaper.exe'))
    if ((Split-Path $scriptsDir -Leaf) -ne 'Scripts' -or -not $isReaper) {
        throw "This repository must be cloned into <REAPER>\Scripts. No REAPER install was found at $reaperRoot."
    }
    Write-Host "[OK] REAPER found at $reaperRoot"
}

function Initialize-Config([string]$SourceUrl) {
    if ($SourceUrl) {
        if (Test-Path $configDir) {
            Write-Host "[OK] Keeping the existing config folder ($configDir)"
            return
        }
        git clone $SourceUrl $configDir
        if ($LASTEXITCODE -ne 0) { throw "Could not clone $SourceUrl" }
    }

    New-Item -ItemType Directory -Force -Path $configDir | Out-Null
    foreach ($example in Get-ChildItem $examplesDir -Filter '*.example') {
        $target = Join-Path $configDir $example.BaseName
        if (Test-Path $target) { continue }
        Copy-Item $example.FullName $target
        Write-Host "[SETUP] Created config\$($example.BaseName)"
    }
}

try {
    Assert-Requirement
    Initialize-Config $ConfigRepo
    & (Join-Path $PSScriptRoot 'install-startup.ps1')
} catch {
    Write-Host "[ERROR] $($_.Exception.Message)"
    exit 1
}

Write-Host '[DONE] Restart REAPER to load the actions. Edit config\sync-mappings.txt to choose what to sync.'
if ($Sync) { & (Join-Path $PSScriptRoot 'sync-config.bat') }
exit 0
