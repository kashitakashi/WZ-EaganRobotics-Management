{
    # Started by start-server.ps1: leave this process with the restart exit code and the
    # wrapper starts a fresh one, so every changed file (server.ps1 too) is loaded.
    # Started by server.ps1 alone: nothing would start it again, so reload in place with
    # Restart-PodeServer instead (modules, routes and views reload, server.ps1 does not).
    . ([scriptblock]::Create($using:SysCommonCode))
    if (-not (Test-SysConfirm 'restart')) { return }
    Save-SysServerState
    if (Test-SysSupervised) {
        Set-Content -Path $SysExitFile -Value 'restart' -NoNewline
        Write-PodeJsonResponse -Value @{ success = $true; mode = 'process'; message = 'Restarting the server process' }
        Close-PodeServer
    } else {
        Write-PodeJsonResponse -Value @{ success = $true; mode = 'reload'; message = 'Reloading the server in place' }
        Restart-PodeServer
    }
}
