{
    # Forgets a button Pi that is no longer used, so its stops stop counting as pressed.
    . ./module/EStop/EStop-Common.ps1
    if (-not (Test-ESRequestKey)) { return }
    $name = [string]$WebEvent.Data.device
    $result = Lock-PodeObject -Name 'EStopLock' -Return -ScriptBlock {
        $devices = Get-PodeState -Name 'EStopDevices'
        if (-not $devices.ContainsKey($name)) { return @{ code = 404; error = 'Unknown button Pi' } }
        Update-ESDevices $devices
        if (-not $devices[$name].offline) { return @{ code = 409; error = 'That button Pi is still reporting. Turn it off first.' } }
        $devices.Remove($name)
        try { Save-ESDevices $devices } catch { Write-WZLog "Button Pi list was not saved: $_" -Level Error -Source 'estop' }
        @{ code = 200; json = (Get-ESPublic -State (Get-PodeState -Name 'EStop') -Plc (Get-PodeState -Name 'EStopPlc') -Devices $devices | ConvertTo-Json -Depth 5) }
    }
    if ($result.code -ne 200) {
        Write-PodeJsonResponse -StatusCode $result.code -Value @{ success = $false; error = $result.error }
        return
    }
    Write-WZLog "Button Pi '$name' removed, from $($WebEvent.Request.RemoteEndPoint.Address)" -Level Warning -Source 'estop'
    Write-PodeJsonResponse -Value $result.json
}
