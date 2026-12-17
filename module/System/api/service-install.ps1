{
    # Writes /etc/systemd/system/wz-server.service for this folder, enables it so the server
    # starts at boot, and, when this server was not started by the service, hands over: a
    # one-off systemd timer starts the service a few seconds from now and this process shuts
    # down, so the service can take port 80.
    . ([scriptblock]::Create($using:SysCommonCode))
    if (-not (Test-SysConfirm 'service')) { return }
    $template = $using:SysServiceTemplate

    $blocker = Get-SysServiceBlocker
    if ($blocker) { Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = $blocker }; return }
    if (-not $template) { Write-PodeJsonResponse -StatusCode 500 -Value @{ success = $false; error = 'deploy/systemd/wz-server.service was missing when the server started.' }; return }

    $log = [System.Collections.Generic.List[string]]::new()
    $result = Lock-PodeObject -Name 'SystemGitLock' -Return -ScriptBlock {
        try { $unit = New-SysServiceUnit $template }
        catch { return @{ ok = $false; error = $_.Exception.Message } }
        try {
            [System.IO.File]::WriteAllText($SysServiceUnitPath, $unit)
            $log.Add("Wrote $SysServiceUnitPath")
        } catch { return @{ ok = $false; error = "Could not write $($SysServiceUnitPath): $($_.Exception.Message)" } }
        foreach ($cmd in @(@('daemon-reload'), @('enable', $SysServiceName))) {
            $r = Invoke-SysSystemctl $cmd
            $log.Add("systemctl $($cmd -join ' ')" + $(if ($r.output) { "`n$($r.output)" }))
            if (-not $r.ok) { return @{ ok = $false; error = "systemctl $($cmd -join ' ') failed" } }
        }
        return @{ ok = $true }
    }
    if (-not $result.ok) {
        $log.Add($result.error)
        Write-PodeJsonResponse -StatusCode 500 -Value @{ success = $false; error = $result.error; output = ($log -join "`n") }
        return
    }

    if (Test-SysUnderService) {
        # Already running as the service: the new unit applies from the next restart.
        Write-PodeJsonResponse -Value @{ success = $true; handover = $false; output = ($log -join "`n"); message = 'Service updated. Restart the server to use the new unit file.' }
        return
    }

    # Hand over to the service. The timer fires after this process has gone, and the unit's
    # Restart= covers the case where port 80 is not free yet.
    $timer = Invoke-SysProcess -FileName 'systemd-run' -ArgumentList @(
        '--on-active=5', '--timer-property=AccuracySec=1s', "--unit=wz-server-handover-$([DateTime]::UtcNow.Ticks)",
        '--collect', 'systemctl', 'start', $SysServiceName) -TimeoutSec 30
    $log.Add('systemd-run: start the service in 5 s' + $(if ($timer.output) { "`n$($timer.output)" }))
    if (-not $timer.ok) {
        Write-PodeJsonResponse -Value @{ success = $true; handover = $false; output = ($log -join "`n"); message = 'Service installed and enabled, but it could not be started from here. It starts at the next boot, or run systemctl start wz-server after shutting this server down.' }
        return
    }
    Save-SysServerState
    Set-Content -Path $SysExitFile -Value 'shutdown' -NoNewline
    Write-PodeJsonResponse -Value @{ success = $true; handover = $true; output = ($log -join "`n"); message = 'Service installed. This server is stopping and the service starts it again in a few seconds.' }
    Close-PodeServer
}
