# Tests Git LFS storage on a real, throwaway Gitea server. Skipped unless GITEA_BIN names a gitea executable.

BeforeDiscovery {
    $script:skipGitea = -not $env:GITEA_BIN
}

BeforeAll {
    if (-not $env:GITEA_BIN) { return }
    Import-Module "$PSScriptRoot\Sandbox.psm1" -Force
    $script:root = New-SandboxRoot
    Initialize-Sandbox $root
    $script:address = '127.0.0.1:30998'
    $data = "$root\gitea".Replace('\', '/')
    New-Item -ItemType Directory $data | Out-Null
    $script:ini = "$data/app.ini"
    Set-Content $ini @"
RUN_MODE = prod
WORK_PATH = $data
[server]
HTTP_ADDR = 127.0.0.1
HTTP_PORT = 30998
ROOT_URL = http://$address/
LFS_START_SERVER = true
DISABLE_SSH = true
OFFLINE_MODE = true
[database]
DB_TYPE = sqlite3
PATH = $data/gitea.db
[security]
INSTALL_LOCK = true
[log]
LEVEL = Error
"@
    cmd /c "`"$env:GITEA_BIN`" migrate --config `"$ini`" >nul 2>&1"
    cmd /c "`"$env:GITEA_BIN`" admin user create --username studio --password Test-pass-1 --email studio@example.com --admin --must-change-password=false --config `"$ini`" >nul 2>&1"

    $script:store = "$root\credentials".Replace('\', '/')
    git config --global credential.helper "store --file='$store'"
    $script:first = New-Machine $root 'first'
    $script:second = New-Machine $root 'second'
    Invoke-Bootstrap $first | Out-Null
    Invoke-Bootstrap $second | Out-Null
    Add-Content "$first\config\project-mappings.txt" "reaper-projects-song: $(New-Remote $root 'reaper-projects-song')"
    Set-Content "$first\config\settings.ini" "[lfs]", "`tserver = http://$address/", "`towner = studio"
    Copy-Item "$first\config\*" "$second\config" -Force
    $script:take = 'Projects\reaper-projects-song\take.wav'
}

AfterAll {
    if ($script:server) { Stop-Process -Id $server.Id -Force; $server.WaitForExit() }
    if ($script:root) { Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue }
}

Describe 'Gitea LFS server' -Skip:$skipGitea {
    It 'only warns when the server is unreachable' {
        (Invoke-Batch "$first\sync-project.bat" '1').Output | Should -Match 'Sync complete'
        [IO.File]::WriteAllBytes("$(Get-Reaper $first)\$take", [byte[]](1..200))
        $result = Invoke-Batch "$first\sync-project.bat" '1'
        $result.Output | Should -Match 'is unreachable'
        git -C "$root\remotes\reaper-projects-song.git" ls-tree --name-only main | Should -Contain 'take.wav'
    }

    It 'uploads what was missed and brings it to another machine' {
        $script:server = Start-Process $env:GITEA_BIN "web --config `"$ini`"" -PassThru -WindowStyle Hidden
        foreach ($attempt in 1..60) {
            if ((cmd /c "curl.exe -s -o nul -w %{http_code} http://$address/api/v1/version") -eq '200') { break }
            Start-Sleep -Milliseconds 500
        }
        [IO.File]::WriteAllText($store, "http://studio:Test-pass-1@127.0.0.1%3a30998`n")

        $result = Invoke-Batch "$first\sync-project.bat" '1'
        $result.Output | Should -Match 'Creating Gitea repo studio/reaper-projects-song'
        $result.Output | Should -Not -Match 'WARNING'

        (Invoke-Batch "$second\sync-project.bat" '1').Output | Should -Match 'Sync complete'
        (Get-FileHash "$(Get-Reaper $second)\$take").Hash | Should -Be (Get-FileHash "$(Get-Reaper $first)\$take").Hash
    }
}
