# Runs the stress test files side by side, each in its own process:  pwsh ./tests/run.ps1
# Only some of them:  pwsh ./tests/run.ps1 -Name Scoring,Admin
# Needs Pode 2.x and Pester 5 or newer, and rights to open port 80 (on Linux: root).
param([string[]]$Name = '*')
$pwsh = (Get-Process -Id $PID).Path
$failed = 0
$jobsRunning = @()
$env:POWERSHELL_TELEMETRY_OPTOUT = '1'
$Name = $Name -split ','   # -File passes a,b as one string
$files = @(Get-ChildItem "$PSScriptRoot/*.Tests.ps1" | Where-Object { $f = $_; $Name | Where-Object { $f.Name -like "$_*" } })
if (-not $files) { throw "No test file matches $($Name -join ', ')" }
# Each test server and mock is a whole PowerShell process: more than 3 files on 4 cores only measures the queue for the CPU
$atOnce = [Math]::Max(1, [Math]::Min(3, [Environment]::ProcessorCount - 1))
$jobs = foreach ($file in $files) {
    while (@($jobsRunning | Where-Object { -not $_.HasExited }).Count -ge $atOnce) { Start-Sleep -Milliseconds 300 }
    $out = [IO.Path]::GetTempFileName()
    $cmd = "`$ProgressPreference = 'SilentlyContinue'; Import-Module Pester -MinimumVersion 5.0; `$PSStyle.OutputRendering = 'PlainText'; `$c = New-PesterConfiguration; `$c.Run.Path = '$($file.FullName)'; `$c.Run.Exit = `$true; `$c.Output.Verbosity = 'Detailed'; Invoke-Pester -Configuration `$c"
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    $p = Start-Process $pwsh -ArgumentList '-NoProfile', '-OutputFormat', 'Text', '-EncodedCommand', $enc -PassThru -RedirectStandardOutput $out -RedirectStandardError "$out.err"
    $jobsRunning += @($p)
    [pscustomobject]@{ Out = $out; Process = $p }
}
foreach ($j in $jobs) {
    $j.Process.WaitForExit()
    Get-Content $j.Out, "$($j.Out).err"
    if ($j.Process.ExitCode -ne 0) { $failed++ }
    Remove-Item $j.Out, "$($j.Out).err"
}
exit $failed
