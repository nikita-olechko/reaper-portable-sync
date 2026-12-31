# Builds throwaway REAPER folders and local bare repositories for the smoke tests.
$repoRoot = Split-Path $PSScriptRoot -Parent

function New-SandboxRoot {
    Join-Path ([IO.Path]::GetTempPath()) "rps-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
}

# Points git at an isolated global config so tests never use the machine's identity or credentials
function Initialize-Sandbox([string]$Root) {
    New-Item -ItemType Directory -Force -Path $Root, "$Root\remotes", "$Root\bin" | Out-Null
    $env:GIT_CONFIG_GLOBAL = "$Root\gitconfig"
    $env:GIT_CONFIG_NOSYSTEM = '1'
    $env:GIT_TERMINAL_PROMPT = '0'
    $env:GH_STUB_ROOT = "$Root\remotes"
    git config --global user.name 'Smoke Test'
    git config --global user.email 'smoke@example.com'
    git config --global init.defaultBranch main
    git config --global core.autocrlf false
    git config --global protocol.file.allow always
    Copy-Item "$PSScriptRoot\gh-stub.cmd" "$Root\bin\gh.cmd"
    $env:PATH = "$Root\bin;$env:PATH"
}

# Creates a REAPER folder with a copy of this repository in Scripts and returns the copy's path
function New-Machine([string]$Root, [string]$Name) {
    $reaper = "$Root\$Name\REAPER"
    $scripts = "$reaper\Scripts\reaper-portable-sync"
    New-Item -ItemType Directory -Force -Path $scripts | Out-Null
    New-Item -ItemType File -Path "$reaper\reaper.ini" | Out-Null
    Get-ChildItem $repoRoot -Exclude '.git', 'config', 'last-project.txt' | Copy-Item -Destination $scripts -Recurse
    return $scripts
}

function New-Remote([string]$Root, [string]$Name) {
    git init --bare --quiet "$Root\remotes\$Name.git"
    return "file:///$Root/remotes/$Name.git".Replace('\', '/')
}

function Get-Reaper([string]$Scripts) {
    Split-Path (Split-Path $Scripts -Parent) -Parent
}

function Invoke-Bootstrap([string]$Scripts, [string[]]$Arguments) {
    $output = powershell -NoProfile -ExecutionPolicy Bypass -File "$Scripts\bootstrap.ps1" @Arguments | Out-String
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
}

# Runs a batch file with scripted answers on stdin and returns its exit code and output
function Invoke-Batch([string]$Path, [string[]]$Answers) {
    $answerFile = [IO.Path]::GetTempFileName()
    [IO.File]::WriteAllText($answerFile, (($Answers + '' + '') -join "`r`n"))
    try {
        $output = cmd /c "`"$Path`" < `"$answerFile`" 2>&1" | Out-String
        return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
    } finally {
        Remove-Item $answerFile
    }
}

Export-ModuleMember -Function New-SandboxRoot, Initialize-Sandbox, Get-Reaper, Invoke-Bootstrap, New-Machine, New-Remote, Invoke-Batch
