# Runs every Pester file at the same time, each in its own process.
$logs = Join-Path ([IO.Path]::GetTempPath()) "rps-logs-$PID"
New-Item -ItemType Directory $logs | Out-Null

$runs = foreach ($file in Get-ChildItem $PSScriptRoot -Filter '*.Tests.ps1') {
    $command = "Import-Module Pester -MinimumVersion 5.0; `$ErrorActionPreference = 'Stop'; Invoke-Pester '$($file.FullName)' -Output Detailed -CI"
    $log = Join-Path $logs $file.BaseName
    $process = Start-Process powershell "-NoProfile -ExecutionPolicy Bypass -Command `"$command`"" -PassThru -WindowStyle Hidden `
        -WorkingDirectory $logs -RedirectStandardOutput $log -RedirectStandardError "$log.err"
    # Reading the handle keeps the exit code available after the process ends
    $null = $process.Handle
    [pscustomobject]@{ Process = $process; Log = $log }
}

$failed = 0
foreach ($run in $runs) {
    $run.Process.WaitForExit()
    Get-Content $run.Log, "$($run.Log).err"
    if ($run.Process.ExitCode -ne 0) { $failed++ }
}
Remove-Item $logs -Recurse -Force
Write-Host "Test files failed: $failed"
exit $failed
