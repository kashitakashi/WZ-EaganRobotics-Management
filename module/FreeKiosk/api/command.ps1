{
    . ./module/FreeKiosk/FreeKiosk-Common.ps1
    $kiosk = Get-FKKiosk -Id ([string]$WebEvent.Parameters['id'])
    if (-not $kiosk) {
        Write-PodeJsonResponse -StatusCode 404 -Value @{ success = $false; error = 'Unknown kiosk' }
        return
    }
    try { $cmd = Get-FKCommand -Action ([string]$WebEvent.Data.action) -Data $WebEvent.Data }
    catch {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = $_.Exception.Message }
        return
    }
    $r = Invoke-FKApi -Kiosk $kiosk -Method $cmd.Method -Path $cmd.Path -Body $cmd.Body
    Write-PodeJsonResponse -Depth 6 -StatusCode $(if ($r.ok) { 200 } else { 502 }) -Value @{
        success = $r.ok
        action  = [string]$WebEvent.Data.action
        data    = $r.data
        error   = $r.error
    }
}
