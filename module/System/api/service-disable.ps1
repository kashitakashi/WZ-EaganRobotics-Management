{
    # Stops the service starting at boot. The running server keeps running, and Restart
    # on /system still works until the container reboots.
    . ([scriptblock]::Create($using:SysCommonCode))
    if (-not (Test-SysConfirm 'service-disable')) { return }
    $r = Invoke-SysServiceToggle 'disable'
    Write-PodeJsonResponse -StatusCode $(if ($r.ok) { 200 } else { 500 }) -Value @{ success = $r.ok; output = $r.output; error = $(if (-not $r.ok) { $r.output }); message = 'Service disabled: the server no longer starts at boot. It keeps running for now.' }
}
