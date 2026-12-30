{
    # Press or clear one stop:
    #   { "target": "R1", "type": "estop", "action": "press" }
    # target: R1-R3, B1-B3, field, or all (all can only be cleared)
    # type:   estop (default) or astop; the field has only an estop
    # A press stays on until something clears it. Buttons on a Pi are separate, see buttons.ps1.
    . ./module/EStop/EStop-Common.ps1
    if (-not (Test-ESRequestKey)) { return }

    $target = [string]$WebEvent.Data.target
    $type   = [string]$WebEvent.Data.type
    $action = [string]$WebEvent.Data.action
    if (-not $type) { $type = 'estop' }

    $problem = if ($action -notin @('press', 'clear')) { 'action must be press or clear' }
               elseif ($type -notin @('estop', 'astop')) { 'type must be estop or astop' }
               elseif ($target -notin ($ESStations + @('field', 'all'))) { 'target must be R1, R2, R3, B1, B2, B3, field or all' }
               elseif ($target -eq 'field' -and $type -ne 'estop') { 'the field has only an estop' }
               elseif ($target -eq 'all' -and $action -ne 'clear') { 'all can only be cleared; press field to stop everything' }
    if ($problem) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = $problem }
        return
    }

    $pressed = $action -eq 'press'
    $result = Lock-PodeObject -Name 'EStopLock' -Return -ScriptBlock {
        $state = Get-PodeState -Name 'EStop'
        if ($target -eq 'field') { $state.field = $pressed }
        elseif ($target -eq 'all') {
            $state.field = $false
            foreach ($s in $ESStations) { $state.stations[$s].estop = $false; $state.stations[$s].astop = $false }
        }
        else { $state.stations[$target.ToUpper()][$type.ToLower()] = $pressed }
        $state.changed = (Get-Date).ToString('o')
        Set-PodeState -Name 'EStop' -Value $state | Out-Null

        # The change already counts; a full disk must not undo a press.
        $saveError = ''
        try { Save-ESState $state } catch { $saveError = [string]$_ }
        @{
            saveError = $saveError
            json = Get-ESPublic -State $state -Plc (Get-PodeState -Name 'EStopPlc') -Devices (Get-PodeState -Name 'EStopDevices') | ConvertTo-Json -Depth 5
        }
    }

    Write-WZLog "$target $type $action, from $($WebEvent.Request.RemoteEndPoint.Address)" -Level Warning -Source 'estop'
    if ($result.saveError) {
        Write-WZLog "E-stop state was not saved, a restart would forget it: $($result.saveError)" -Level Error -Source 'estop'
    }
    Write-PodeJsonResponse -Value $result.json
}
