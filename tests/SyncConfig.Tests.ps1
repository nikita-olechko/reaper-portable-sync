# Tests for sync-config.bat. Remotes are local bare repositories, so nothing touches the network.

BeforeAll {
    Import-Module "$PSScriptRoot\Sandbox.psm1" -Force
    $script:root = New-SandboxRoot
    Initialize-Sandbox $root
    $script:first = New-Machine $root 'first'
    $script:second = New-Machine $root 'second'
    Invoke-Bootstrap $first | Out-Null
    Invoke-Bootstrap $second | Out-Null
}

AfterAll {
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'sync-config' {
    It 'reports when no folder is mapped' {
        (Invoke-Batch "$first\sync-config.bat").Output | Should -Match 'No valid mappings found'
    }

    It 'pushes existing files to an empty remote and pulls them on another machine' {
        $url = New-Remote $root 'fx-chains'
        Add-Content "$first\config\sync-mappings.txt" "FXChains: $url"
        $chains = "$(Get-Reaper $first)\FXChains"
        New-Item -ItemType Directory $chains | Out-Null
        Set-Content "$chains\vocal.RfxChain" 'chain'

        $result = Invoke-Batch "$first\sync-config.bat" '1'
        $result.Output | Should -Match 'Sync complete'

        Copy-Item "$first\config\sync-mappings.txt" "$second\config\sync-mappings.txt"
        (Invoke-Batch "$second\sync-config.bat" '1').Output | Should -Match 'Sync complete'
        "$(Get-Reaper $second)\FXChains\vocal.RfxChain" | Should -Exist
    }

    It 'merges a folder that already has files with a remote that has history' {
        $url = "file:///$root/remotes/fx-chains.git".Replace('\', '/')
        $third = New-Machine $root 'third'
        Invoke-Bootstrap $third | Out-Null
        Add-Content "$third\config\sync-mappings.txt" "FXChains: $url"
        $chains = "$(Get-Reaper $third)\FXChains"
        New-Item -ItemType Directory $chains | Out-Null
        Set-Content "$chains\drums.RfxChain" 'drums'

        (Invoke-Batch "$third\sync-config.bat" '1').Output | Should -Match 'Sync complete'
        "$chains\vocal.RfxChain" | Should -Exist
        git -C "$root\remotes\fx-chains.git" ls-tree --name-only main | Should -Contain 'drums.RfxChain'
    }

    It 'syncs concurrently' {
        Set-Content "$(Get-Reaper $second)\FXChains\bass.RfxChain" 'bass'
        (Invoke-Batch "$second\sync-config.bat" '2').Output | Should -Match 'Sync complete'
        git -C "$root\remotes\fx-chains.git" ls-tree --name-only main | Should -Contain 'bass.RfxChain'
    }

    It 'runs from REAPER when the path has spaces and parentheses' -Skip:(-not (Get-Command lua -ErrorAction SilentlyContinue)) {
        $machine = New-Machine $root 'Program Files (x86)'
        Invoke-Bootstrap $machine | Out-Null
        Copy-Item "$second\config\sync-mappings.txt" "$machine\config\sync-mappings.txt"
        $reaper = (Get-Reaper $machine).Replace('\', '/')

        $output = '1', '', '' | lua "$PSScriptRoot\run-action.lua" "$machine\sync-config.lua" $reaper 'Win64' 2>&1 | Out-String
        $output | Should -Match 'Sync complete'
        "$reaper/FXChains/vocal.RfxChain" | Should -Exist
    }

    It 'reports a folder that cannot be synced' {
        Add-Content "$first\config\sync-mappings.txt" "Missing: file:///$root/remotes/missing.git".Replace('\', '/')
        (Invoke-Batch "$first\sync-config.bat" '1').Output | Should -Match '\[FAILED\] Missing'
    }
}
