param(
    [string]$RepoPath = ".",
    [double]$MinSizeGB = 2
)

$ErrorActionPreference = "Stop"

try {
    $resolvedRepoPath = (Resolve-Path -LiteralPath $RepoPath).Path
} catch {
    Write-Host "[ERROR] Repo path does not exist: $RepoPath"
    exit 1
}

$gitTopLevel = ""
try {
    $gitTopLevel = (& git -C $resolvedRepoPath rev-parse --show-toplevel 2>$null).Trim()
} catch {
    $gitTopLevel = ""
}

if ([string]::IsNullOrWhiteSpace($gitTopLevel)) {
    Write-Host "[ERROR] Not a git repository: $resolvedRepoPath"
    exit 1
}

$repoRoot = (Resolve-Path -LiteralPath $gitTopLevel).Path
$gitignorePath = Join-Path $repoRoot ".gitignore"
$sizeThresholdBytes = [int64]($MinSizeGB * 1GB)

function Get-RepoRelativePath {
    param(
        [string]$RootPath,
        [string]$FullPath
    )

    $root = $RootPath.Replace('\', '/').TrimEnd('/') + '/'
    return $FullPath.Replace('\', '/').Substring($root.Length)
}

Write-Host "[INFO] Repository: $repoRoot"
Write-Host "[INFO] Size threshold: $MinSizeGB GB ($sizeThresholdBytes bytes)"

$largeFiles = Get-ChildItem -LiteralPath $repoRoot -Recurse -File -Force |
    Where-Object {
        $_.Length -gt $sizeThresholdBytes -and
        $_.FullName -notmatch "[\\/]\.git([\\/]|$)"
    } |
    Sort-Object FullName

if (-not $largeFiles) {
    Write-Host "[INFO] No files over $MinSizeGB GB found."
    exit 0
}

$existingEntries = @{}
if (Test-Path -LiteralPath $gitignorePath) {
    Get-Content -LiteralPath $gitignorePath | ForEach-Object {
        $line = $_.Trim()
        if ($line -ne "") {
            $existingEntries[$line] = $true
        }
    }
}

$newEntries = New-Object System.Collections.Generic.List[string]

foreach ($file in $largeFiles) {
    $relativePath = Get-RepoRelativePath -RootPath $repoRoot -FullPath $file.FullName
    if (-not $existingEntries.ContainsKey($relativePath)) {
        $newEntries.Add($relativePath)
        $existingEntries[$relativePath] = $true
    }
}

if ($newEntries.Count -eq 0) {
    Write-Host "[INFO] All large files are already listed in .gitignore."
    exit 0
}

if (-not (Test-Path -LiteralPath $gitignorePath)) {
    New-Item -ItemType File -Path $gitignorePath -Force | Out-Null
}

Add-Content -LiteralPath $gitignorePath -Value ""
Add-Content -LiteralPath $gitignorePath -Value "# Auto-added large files over $MinSizeGB GB"
foreach ($entry in $newEntries) {
    Add-Content -LiteralPath $gitignorePath -Value $entry
}

Write-Host "[SUCCESS] Added $($newEntries.Count) large file(s) to .gitignore:"
foreach ($entry in $newEntries) {
    Write-Host "  - $entry"
}

exit 0
