{
    # Whether the systemd service is installed, enabled and running, and whether this
    # server can install it (Linux, systemd, running as root).
    . ([scriptblock]::Create($using:SysCommonCode))
    $s = Get-SysServiceStatus $using:SysServiceTemplate
    $s.success = $true
    Write-PodeJsonResponse -Value $s
}
