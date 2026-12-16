{
    . ./module/FreeKiosk/FreeKiosk-Common.ps1
    $kiosk = Get-FKKiosk -Id ([string]$WebEvent.Parameters['id'])
    if (-not $kiosk) {
        Write-PodeJsonResponse -StatusCode 404 -Value @{ success = $false; error = 'Unknown kiosk' }
        return
    }
    $r = Invoke-FKApi -Kiosk $kiosk -Path '/api/status' -TimeoutSec 4
    Write-PodeJsonResponse -Depth 8 -Value @{
        success = $true
        kiosk   = (ConvertTo-FKPublic $kiosk)
        online  = $r.ok
        status  = $r.data
        error   = $r.error
    }
}
