{
    # Turn logging of every web request on for a while, or off.  { minutes: 0..240 }
    # It stops by itself, so a busy event day does not fill the disk if someone forgets it.
    $m = 0
    if ($null -ne $WebEvent.Data.minutes -and -not [int]::TryParse([string]$WebEvent.Data.minutes, [ref]$m)) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = 'minutes must be a number' }
        return
    }
    $m = [math]::Min([math]::Max($m, 0), 240)
    $until = if ($m -gt 0) { [datetime]::Now.AddMinutes($m).ToString('o') } else { $null }
    Lock-PodeObject -ScriptBlock { Set-PodeState -Name 'WZLogRequestsUntil' -Value $until | Out-Null }
    if ($m -gt 0) { Write-WZLog "Logging every web request for $m minutes (turned on from $($WebEvent.Request.RemoteEndPoint.Address))" -Source 'logs' }
    else { Write-WZLog 'Web request logging turned off' -Source 'logs' }
    Write-PodeJsonResponse -Value @{ success = $true; requests = ($m -gt 0); requestsUntil = $until }
}
