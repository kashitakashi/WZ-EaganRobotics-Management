{
    # Log files on disk, how long they are kept, and whether every web request is being logged.
    . ([scriptblock]::Create($using:SysLoggingCode))
    $until = Get-PodeState -Name 'WZLogRequestsUntil'
    $on = ($until -and ([datetime]$until -gt [datetime]::Now))
    Write-PodeJsonResponse -Depth 4 -Value @{
        success       = $true
        folder        = (Join-Path (Get-PodeServerPath) 'log')
        maxDays       = $WZLogMaxDays
        requests      = $on
        requestsUntil = if ($on) { ([datetime]$until).ToString('yyyy-MM-ddTHH:mm:sszzz') } else { '' }
        underService  = ($env:WZ_SERVICE -eq 'wz-server')
        files         = @(Get-WZLogFiles | ForEach-Object { @{ name = $_.Name; log = $_.Log; size = $_.Size; date = $_.Date.ToString('yyyy-MM-dd') } })
    }
}
