# Moves a repo's Git LFS objects to and from their server.
# Uses the repo's own remote (GitHub) by default, or the Gitea server set in config/settings.ini.
#   Configure: enables LFS and, with a Gitea server, points .lfsconfig at it (local only, no network)
#   Download:  fetches LFS objects for the current checkout
#   Upload:    uploads every local LFS object the server is missing
# Exit 1 means LFS objects did not transfer. Git commits can still be pushed.
param(
    [Parameter(Mandatory)][ValidateSet('Configure', 'Download', 'Upload')][string]$Action,
    [Parameter(Mandatory)][string]$RepoPath,
    # Repo name or URL; the last path segment names the repo on the server
    [Parameter(Mandatory)][string]$Repo,
    [string]$ServerUrl,
    [string]$Owner
)

$settingsFile = Join-Path (Split-Path $PSScriptRoot -Parent) 'config/settings.ini'
if (-not $ServerUrl -and (Test-Path -LiteralPath $settingsFile)) {
    $ServerUrl = git config -f $settingsFile --get lfs.server
    $Owner = git config -f $settingsFile --get lfs.owner
}
if ($ServerUrl -and -not $Owner) {
    Write-Host "[WARNING] lfs.server is set but lfs.owner is not. Add your Gitea user name to $settingsFile."
    exit 1
}
$ServerUrl = "$ServerUrl".TrimEnd('/')

$repoName = ($Repo.Trim().TrimEnd('/') -split '[\\/]')[-1] -replace '\.git$', ''
$lfsUrl = "$ServerUrl/$Owner/$repoName.git/info/lfs"
$apiUrl = "$ServerUrl/api/v1"

function Set-LfsConfig {
    git -C $RepoPath lfs install --local | Out-Null
    if (-not $ServerUrl) { return }
    $file = Join-Path $RepoPath '.lfsconfig'
    if ((Test-Path $file) -and (git config -f $file --get lfs.url) -eq $lfsUrl) { return }
    git config -f $file lfs.url $lfsUrl
    Write-Host "[LFS] Using $lfsUrl"
}

function Test-LfsInUse {
    [bool](git -C $RepoPath lfs ls-files 2>$null | Select-Object -First 1)
}

function Test-ServerReachable {
    try {
        Invoke-WebRequest "$apiUrl/version" -UseBasicParsing -TimeoutSec 5 | Out-Null
        return $true
    } catch {
        return $false
    }
}

function Invoke-CredentialHelper([string]$Command, [string[]]$Fields) {
    # A BOM on piped input hides the first field from git
    $previous = [Console]::InputEncoding
    [Console]::InputEncoding = New-Object System.Text.UTF8Encoding $false
    try {
        $Fields + '' | git credential $Command
    } finally {
        [Console]::InputEncoding = $previous
    }
}

function Get-StatusCode([string]$Method, [string]$Url, [hashtable]$Headers, [string]$Body) {
    $request = @{ Uri = $Url; Method = $Method; Headers = $Headers; UseBasicParsing = $true; TimeoutSec = 15 }
    if ($Body) { $request.Body = $Body; $request.ContentType = 'application/json' }
    try {
        return [int](Invoke-WebRequest @request).StatusCode
    } catch {
        if ($_.Exception.Response) { return [int]$_.Exception.Response.StatusCode }
        return 0
    }
}

# Git LFS needs an empty Gitea repo of the same name to store objects under
function Confirm-GiteaRepo {
    $uri = [Uri]$ServerUrl
    $target = @("protocol=$($uri.Scheme)", "host=$($uri.Authority)")
    $credential = Invoke-CredentialHelper 'fill' $target
    if (-not $credential) {
        Write-Host '[WARNING] No Gitea login available.'
        return $false
    }

    $user = ($credential | Where-Object { $_ -like 'username=*' }) -replace '^username=', ''
    $pass = ($credential | Where-Object { $_ -like 'password=*' }) -replace '^password=', ''
    $token = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("${user}:${pass}"))
    $headers = @{ Authorization = "Basic $token" }

    $status = Get-StatusCode 'GET' "$apiUrl/repos/$Owner/$repoName" $headers
    if ($status -eq 404) {
        Write-Host "[LFS] Creating Gitea repo $Owner/$repoName"
        $body = @{ name = $repoName; private = $true; auto_init = $false } | ConvertTo-Json
        $status = Get-StatusCode 'POST' "$apiUrl/user/repos" $headers $body
    }

    if ($status -eq 401) {
        Invoke-CredentialHelper 'reject' $credential | Out-Null
        Write-Host '[WARNING] Gitea rejected the login. It will be asked for again on the next sync.'
        return $false
    }
    if ($status -lt 200 -or $status -ge 300) {
        Write-Host "[WARNING] Could not prepare Gitea repo $Owner/$repoName (HTTP $status)."
        return $false
    }

    Invoke-CredentialHelper 'approve' $credential | Out-Null
    return $true
}

if ($Action -eq 'Configure') {
    Set-LfsConfig
    exit 0
}

if (-not (Test-LfsInUse)) { exit 0 }

if ($ServerUrl) {
    if (-not (Test-ServerReachable)) {
        Write-Host "[WARNING] LFS $Action skipped: $ServerUrl is unreachable."
        exit 1
    }
    if (-not (Confirm-GiteaRepo)) { exit 1 }
}

# Run outside a function so git's progress output reaches the console
if ($Action -eq 'Download') {
    git -C $RepoPath lfs pull
} else {
    # Older objects may exist only on another machine, so missing ones must not block the rest
    git -C $RepoPath -c lfs.allowincompletepush=true lfs push --all origin
}
if ($LASTEXITCODE -ne 0) {
    Write-Host "[WARNING] LFS $Action did not finish for $repoName."
    exit 1
}
exit 0
