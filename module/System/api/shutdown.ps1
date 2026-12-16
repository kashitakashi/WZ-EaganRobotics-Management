{
    # Stops the server for good. start-server.ps1 does not start it again; someone has
    # to run it at the server's console.
    . ([scriptblock]::Create($using:SysCommonCode))
    if (-not (Test-SysConfirm 'shutdown')) { return }
    Save-SysServerState
    Set-Content -Path $SysExitFile -Value 'shutdown' -NoNewline
    Write-PodeJsonResponse -Value @{ success = $true; message = 'Server is shutting down' }
    Close-PodeServer
}
