# Tests for bootstrap.ps1. Remotes are local bare repositories, so nothing touches the network.

BeforeAll {
    Import-Module "$PSScriptRoot\Sandbox.psm1" -Force
    $script:root = New-SandboxRoot
    Initialize-Sandbox $root
    $script:first = New-Machine $root 'first'
    $script:second = New-Machine $root 'second'
}

AfterAll {
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}

Describe 'bootstrap' {
    It 'creates the config folder and the startup block' {
        $startup = "$(Split-Path $first -Parent)\__startup.lua"
        Set-Content $startup '-- existing startup code'

        (Invoke-Bootstrap $first).ExitCode | Should -Be 0
        (Invoke-Bootstrap $first).ExitCode | Should -Be 0

        'sync-mappings.txt', 'project-mappings.txt', 'settings.ini' | ForEach-Object { "$first\config\$_" | Should -Exist }
        $text = Get-Content $startup -Raw
        $text | Should -Match 'existing startup code'
        [regex]::Matches($text, 'reaper-portable-sync: start').Count | Should -Be 1
        $text | Should -Match '/Scripts/reaper-portable-sync/startup.lua'
    }

    It 'refuses to run outside a REAPER install' {
        $stray = "$root\stray\reaper-portable-sync"
        New-Item -ItemType Directory -Force -Path (Split-Path $stray -Parent) | Out-Null
        Copy-Item $first $stray -Recurse
        (Invoke-Bootstrap $stray).ExitCode | Should -Be 1
    }

    It 'clones an existing config repository' {
        $url = New-Remote $root 'config'
        git -C "$first\config" init --quiet
        git -C "$first\config" add .
        git -C "$first\config" commit --quiet -m 'Add config'
        git -C "$first\config" remote add origin $url
        git -C "$first\config" push --quiet -u origin main

        (Invoke-Bootstrap $second @('-ConfigRepo', $url)).ExitCode | Should -Be 0
        "$second\config\.git" | Should -Exist
    }
}
