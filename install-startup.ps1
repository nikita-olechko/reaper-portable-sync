# Adds a block to <REAPER>/Scripts/__startup.lua that runs this repository's startup.lua when REAPER starts.
$ErrorActionPreference = 'Stop'

$startupFile = Join-Path (Split-Path $PSScriptRoot -Parent) '__startup.lua'
$template = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'lib/startup-block.lua.template')) -replace "`r`n", "`n"
$block = $template.TrimEnd("`n").Replace('{{FOLDER}}', (Split-Path $PSScriptRoot -Leaf)) + "`n"

$current = if (Test-Path -LiteralPath $startupFile) { [IO.File]::ReadAllText($startupFile) -replace "`r`n", "`n" } else { '' }
$pattern = '(?s)-- reaper-portable-sync: start.*?-- reaper-portable-sync: end\n?'
$existing = [regex]::Match($current, $pattern)

if ($existing.Success) {
    $updated = $current.Remove($existing.Index, $existing.Length).Insert($existing.Index, $block)
} else {
    $separator = if ($current.Trim()) { "`n`n" } else { '' }
    $updated = $current.TrimEnd("`n") + $separator + $block
}

if ($updated -ne $current) {
    [IO.File]::WriteAllText($startupFile, $updated, (New-Object Text.UTF8Encoding $false))
    Write-Host "[SETUP] Registered actions to load on REAPER start ($startupFile)"
}
