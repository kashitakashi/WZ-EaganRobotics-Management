{
    . ./module/FieldPi/FieldPi-Common.ps1
    if (-not (Test-ESRequestKey)) { return }
    $service = [string]$WebEvent.Data.service
    if ($service -cnotin @('ledout', 'estop', 'sensorin')) { Write-FPError 400 'service must be ledout, estop or sensorin'; return }
    $pi = Get-FPFromRequest
    if (-not $pi) { return }
    if (-not (Test-FPMatchAllows)) { return }
    $r = Invoke-FPApi -Pi $pi -Path "/api/service/$service/restart" -Body @{}
    if ($r.error) { Write-FPError $r.code $r.error; return }
    Write-WZLog "Field Pi '$($pi.name)': $service restarted, from $($WebEvent.Request.RemoteEndPoint.Address)" -Level Warning -Source 'fieldpi'
    Write-PodeJsonResponse -Value @{ success = $true }
}
