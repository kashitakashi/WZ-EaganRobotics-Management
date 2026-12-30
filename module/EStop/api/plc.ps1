{
    # The software PLC calls this several times a second. It sends whether Cheesy Arena Lite
    # is connected and the coils Lite wrote, and gets the stops back.
    . ./module/EStop/EStop-Common.ps1
    if (-not (Test-ESRequestKey)) { return }

    $lite  = $WebEvent.Data.lite -eq $true
    $coils = @($WebEvent.Data.coils | Where-Object { $_ -is [bool] } | Select-Object -First 9)
    $out = Lock-PodeObject -Name 'EStopLock' -Return -ScriptBlock {
        Set-PodeState -Name 'EStopPlc' -Value @{ seen = (Get-ESNow); lite = $lite; coils = $coils } | Out-Null
        $state = Get-PodeState -Name 'EStop'
        @{ field = $state.field; stations = $state.stations } | ConvertTo-Json -Depth 5
    }
    Write-PodeJsonResponse -Value $out
}
