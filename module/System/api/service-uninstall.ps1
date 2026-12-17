{
    # Disables the service and deletes its unit file. When this server runs under the
    # service it then shuts down (exit 0, so systemd does not start it again); start it at
    # the console with start-server.ps1 after that.
    . ([scriptblock]::Create($using:SysCommonCode))
    if (-not (Test-SysConfirm 'service-uninstall')) { return }
    $blocker = Get-SysServiceBlocker
    if ($blocker) { Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = $blocker }; return }

    $result = Lock-PodeObject -Name 'SystemGitLock' -Return -ScriptBlock {
        $log = [System.Collections.Generic.List[string]]::new()
        if (Test-Path $SysServiceUnitPath) {
            $r = Invoke-SysSystemctl @('disable', $SysServiceName)
            $log.Add("systemctl disable $SysServiceName" + $(if ($r.output) { "`n$($r.output)" }))
            try {
                Remove-Item -Path $SysServiceUnitPath -Force -ErrorAction Stop
                $log.Add("Deleted $SysServiceUnitPath")
            } catch {
                $log.Add("Could not delete $($SysServiceUnitPath): $($_.Exception.Message)")
                return @{ ok = $false; output = ($log -join "`n") }
            }
            $r = Invoke-SysSystemctl @('daemon-reload')
            $log.Add('systemctl daemon-reload' + $(if ($r.output) { "`n$($r.output)" }))
        } else {
            $log.Add("$SysServiceUnitPath is not there; nothing to remove.")
        }
        return @{ ok = $true; output = ($log -join "`n") }
    }
    if (-not $result.ok) {
        Write-PodeJsonResponse -StatusCode 500 -Value @{ success = $false; error = 'Uninstall failed'; output = $result.output }
        return
    }
    if (-not (Test-SysUnderService)) {
        Write-PodeJsonResponse -Value @{ success = $true; stopping = $false; output = $result.output; message = 'Service uninstalled.' }
        return
    }
    Save-SysServerState
    Set-Content -Path $SysExitFile -Value 'shutdown' -NoNewline
    Write-PodeJsonResponse -Value @{ success = $true; stopping = $true; output = $result.output; message = 'Service uninstalled. The server is shutting down; start it again at the console with start-server.ps1.' }
    Close-PodeServer
}
