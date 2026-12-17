{
    # Process facts for the page header, and which restart the server can do.
    . ([scriptblock]::Create($using:SysCommonCode))
    $proc = Get-Process -Id $PID
    $pode = Get-Module -Name Pode | Select-Object -First 1
    Write-PodeJsonResponse -Value @{
        success     = $true
        pid         = $PID
        bootId      = $using:SysBootId
        started     = $proc.StartTime.ToString('o')
        uptimeSec   = [int]((Get-Date) - $proc.StartTime).TotalSeconds
        host        = [System.Environment]::MachineName
        powershell  = $PSVersionTable.PSVersion.ToString()
        pode        = if ($pode) { $pode.Version.ToString() } else { '' }
        supervised  = (Test-SysSupervised)
        service     = (Test-SysUnderService)
        restartMode = if (Test-SysSupervised) { 'process' } else { 'reload' }
    }
}
