{
    # A button Pi sends every button it has, several times a second:
    #   { "device": "red", "buttons": [ { "target": "R1", "type": "estop", "pressed": false } ] }
    . ./module/EStop/EStop-Common.ps1
    if (-not (Test-ESRequestKey)) { return }

    $name = [string]$WebEvent.Data.device
    $problem = ''
    $buttons = [System.Collections.Generic.List[object]]::new()
    if ($name -notmatch '^[A-Za-z0-9_-]{1,32}$') { $problem = 'device must be 1 to 32 letters, digits, - or _' }
    foreach ($b in @($WebEvent.Data.buttons)) {
        $target = [string]$b.target
        $type = [string]$b.type
        if ($target -cnotin ($ESStations + @('field'))) { $problem = 'target must be R1, R2, R3, B1, B2, B3 or field'; break }
        if ($type -cnotin @('estop', 'astop')) { $problem = 'type must be estop or astop'; break }
        if ($target -eq 'field' -and $type -ne 'estop') { $problem = 'the field has only an estop'; break }
        if ($b.pressed -isnot [bool]) { $problem = 'pressed must be true or false'; break }
        $buttons.Add(@{ target = $target; type = $type; pressed = $b.pressed })
    }
    if (-not $problem -and -not $buttons.Count) { $problem = 'buttons is empty' }
    if ($problem) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = $problem }
        return
    }

    Lock-PodeObject -Name 'EStopLock' -ScriptBlock {
        $devices = Get-PodeState -Name 'EStopDevices'
        $old = $devices[$name]
        $was = @{}
        foreach ($b in @($old.buttons | Where-Object { $_ })) { $was["$($b.target) $($b.type)"] = $b.pressed }
        $devices[$name] = @{ seen = (Get-ESNow); offline = [bool]$old.offline; buttons = $buttons.ToArray() }
        Update-ESDevices $devices

        $layout = @($buttons | ForEach-Object { "$($_.target) $($_.type)" } | Sort-Object -Unique) -join ','
        if (-not $old -or $layout -ne (@($was.Keys | Sort-Object) -join ',')) {
            Write-WZLog "Button Pi '$name' at $($WebEvent.Request.RemoteEndPoint.Address) has: $layout" -Source 'estop'
            try { Save-ESDevices $devices } catch { Write-WZLog "Button Pi list was not saved: $_" -Level Error -Source 'estop' }
        }
        foreach ($b in $buttons) {
            if ($b.pressed -ne [bool]$was["$($b.target) $($b.type)"]) {
                Write-WZLog "$($b.target) $($b.type) button $(if ($b.pressed) { 'pressed' } else { 'released' }) on '$name'" -Level Warning -Source 'estop'
            }
        }
    }
    Write-PodeJsonResponse -Value @{ success = $true }
}
