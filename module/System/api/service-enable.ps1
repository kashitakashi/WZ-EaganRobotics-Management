{
    # Starts the service at boot again. Does not start or stop the running server.
    . ([scriptblock]::Create($using:SysCommonCode))
    if (-not (Test-SysConfirm 'service-enable')) { return }
    $r = Invoke-SysServiceToggle 'enable'
    Write-PodeJsonResponse -StatusCode $(if ($r.ok) { 200 } else { 500 }) -Value @{ success = $r.ok; output = $r.output; error = $(if (-not $r.ok) { $r.output }); message = 'Service enabled: the server starts at boot.' }
}
