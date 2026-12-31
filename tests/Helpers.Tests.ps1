# Tests for the LFS and .gitignore helpers. Remotes are local bare repositories, so nothing touches the network.

BeforeAll {
    Import-Module "$PSScriptRoot\Sandbox.psm1" -Force
    $script:root = New-SandboxRoot
    Initialize-Sandbox $root
    $script:first = New-Machine $root 'first'
    Invoke-Bootstrap $first | Out-Null
}

AfterAll {
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'lfs-server' {
    It 'points a repo at the configured server only when one is set' {
        $repo = "$root\lfs-repo"
        git init --quiet $repo
        $script = "$first\lfs\lfs-server.ps1"

        powershell -NoProfile -ExecutionPolicy Bypass -File $script -Action Configure -RepoPath $repo -Repo 'https://example.com/me/song.git'
        "$repo\.lfsconfig" | Should -Not -Exist

        git config -f "$first\config\settings.ini" lfs.server 'https://gitea.example.com/'
        git config -f "$first\config\settings.ini" lfs.owner 'me'
        powershell -NoProfile -ExecutionPolicy Bypass -File $script -Action Configure -RepoPath $repo -Repo 'https://example.com/me/song.git'
        git config -f "$repo\.lfsconfig" --get lfs.url | Should -Be 'https://gitea.example.com/me/song.git/info/lfs'
    }
}

Describe 'add-large-to-gitignore' {
    It 'adds files over the limit once' {
        $repo = "$root\large-repo"
        git init --quiet $repo
        New-Item -ItemType Directory "$repo\media" | Out-Null
        [IO.File]::WriteAllBytes("$repo\media\big.wav", (New-Object byte[] 4096))
        Set-Content "$repo\small.txt" 'small'

        1..2 | ForEach-Object {
            powershell -NoProfile -ExecutionPolicy Bypass -File "$first\add-large-to-gitignore.ps1" -RepoPath $repo -MinSizeGB 0.000001 | Out-Null
        }
        $entries = Get-Content "$repo\.gitignore" | Where-Object { $_ -and $_ -notmatch '^#' }
        $entries | Should -Be 'media/big.wav'
    }
}
