# Tests for add-project and sync-project. Remotes are local bare repositories, so nothing touches the network.

BeforeAll {
    Import-Module "$PSScriptRoot\Sandbox.psm1" -Force
    $script:root = New-SandboxRoot
    Initialize-Sandbox $root
    $script:first = New-Machine $root 'first'
    $script:second = New-Machine $root 'second'
    Invoke-Bootstrap $first | Out-Null

    $script:configUrl = New-Remote $root 'config'
    git -C "$first\config" init --quiet
    git -C "$first\config" add .
    git -C "$first\config" commit --quiet -m 'Add config'
    git -C "$first\config" remote add origin $configUrl
    git -C "$first\config" push --quiet -u origin main 2>$null
    Invoke-Bootstrap $second @('-ConfigRepo', $configUrl) | Out-Null
}

AfterAll {
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'projects' {
    It 'creates a project with add-project.bat' {
        $result = Invoke-Batch "$first\add-project.bat" 'batch-song'
        $result.Output | Should -Match 'Project created successfully'
        "$root\remotes\reaper-projects-batch-song.git" | Should -Exist
        Get-Content "$first\config\project-mappings.txt" -Raw | Should -Match 'reaper-projects-batch-song: file:'
        git -C "$root\remotes\config.git" show main:project-mappings.txt | Out-String | Should -Match 'batch-song'
    }

    It 'creates a project with add-project.lua' -Skip:(-not (Get-Command lua -ErrorAction SilentlyContinue)) {
        $reaper = (Get-Reaper $first).Replace('\', '/')
        $output = lua "$PSScriptRoot\run-action.lua" "$first\add-project.lua" $reaper 'Win64' 'lua-song' | Out-String
        $output | Should -Match 'DIALOG: Project created\.'
        $output | Should -Not -Match 'Needs attention'
        git -C "$root\remotes\reaper-projects-lua-song.git" ls-tree --name-only main | Should -Contain '.gitattributes'
    }

    It 'registers the actions on REAPER start' -Skip:(-not (Get-Command lua -ErrorAction SilentlyContinue)) {
        $output = lua "$PSScriptRoot\run-action.lua" "$(Split-Path $first -Parent)\__startup.lua" (Get-Reaper $first) 'Win64' | Out-String
        [regex]::Matches($output, 'ACTION: ').Count | Should -Be 3
        $output | Should -Not -Match 'CONSOLE'
    }

    It 'carries audio through Git LFS to another machine' {
        $wav = "$(Get-Reaper $first)\Projects\reaper-projects-batch-song\take.wav"
        [IO.File]::WriteAllBytes($wav, [byte[]](1..200))
        $result = Invoke-Batch "$first\sync-project.bat" '1'
        $result.Output | Should -Match '1\. reaper-projects-batch-song'
        $result.Output | Should -Match 'Sync complete'
        $result.Output | Should -Not -Match 'WARNING'
        git -C "$root\remotes\reaper-projects-batch-song.git" show main:take.wav | Out-String | Should -Match 'git-lfs'

        (Invoke-Batch "$second\sync-project.bat" '1').Output | Should -Match 'Sync complete'
        $copy = "$(Get-Reaper $second)\Projects\reaper-projects-batch-song\take.wav"
        (Get-FileHash $copy).Hash | Should -Be (Get-FileHash $wav).Hash
    }

    It 'offers another machine a project that moved into a subfolder' {
        $projects = "$(Get-Reaper $first)\Projects"
        New-Item -ItemType Directory "$projects\Album" | Out-Null
        Move-Item "$projects\reaper-projects-batch-song" "$projects\Album"
        # Projects in subfolders are listed last, so batch-song comes after lua-song
        $moved = Invoke-Batch "$first\sync-project.bat" $(if (Get-Command lua -ErrorAction SilentlyContinue) { '2' } else { '1' })
        $moved.Output | Should -Match 'Sync complete for Album\\reaper-projects-batch-song'

        $result = Invoke-Batch "$second\sync-project.bat" @('y', 'n', '', '1')
        $result.Output | Should -Match 'MOVE SUGGESTED'
        "$(Get-Reaper $second)\Projects\Album\reaper-projects-batch-song\take.wav" | Should -Exist
    }

    It 'syncs a new empty repository' {
        Set-Content "$second\config\project-mappings.txt" "reaper-projects-empty: $(New-Remote $root 'reaper-projects-empty')"
        git -C "$second\config" remote remove origin
        $result = Invoke-Batch "$second\sync-project.bat" '1'
        $result.Output | Should -Match 'Sync complete'
        git -C "$root\remotes\reaper-projects-empty.git" ls-tree --name-only main | Should -Contain '.gitattributes'
    }

    It 'syncs from REAPER when the path has spaces and parentheses' -Skip:(-not (Get-Command lua -ErrorAction SilentlyContinue)) {
        $machine = New-Machine $root 'Program Files (x86)'
        Invoke-Bootstrap $machine @('-ConfigRepo', $configUrl) | Out-Null
        $reaper = (Get-Reaper $machine).Replace('\', '/')

        $output = '2', '', '' | lua "$PSScriptRoot\run-action.lua" "$machine\sync-project.lua" $reaper 'Win64' | Out-String
        $output | Should -Match 'Sync complete'
        "$reaper/Projects/Album/reaper-projects-batch-song/take.wav" | Should -Exist
    }

    It 'keeps the history of an existing GitHub repository' {
        $remote = "$root\remotes\reaper-projects-old-song.git"
        git init --bare --quiet --initial-branch=main $remote
        New-Item -ItemType Junction -Path "$root\remotes\reaper-projects-old-song" -Target $remote | Out-Null
        $tree = $null | git -C $remote mktree
        $commit = git -C $remote commit-tree $tree -m 'Existing work'
        git -C $remote update-ref refs/heads/main $commit

        $result = Invoke-Batch "$first\add-project.bat" 'old-song'
        $result.Output | Should -Match 'nothing was pushed'
        $result.Output | Should -Match 'Project created successfully'
        git -C $remote rev-parse main | Should -Be $commit
        git -C "$root\remotes\config.git" show main:project-mappings.txt | Out-String | Should -Match 'old-song'
    }
}
