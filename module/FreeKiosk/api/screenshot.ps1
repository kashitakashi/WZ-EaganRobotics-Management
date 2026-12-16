{
    . ./module/FreeKiosk/FreeKiosk-Common.ps1
    $kiosk = Get-FKKiosk -Id ([string]$WebEvent.Parameters['id'])
    if (-not $kiosk) {
        Set-PodeResponseStatus -Code 404 -Description 'Unknown kiosk'
        return
    }
    $r = Invoke-FKApi -Kiosk $kiosk -Path '/api/screenshot' -TimeoutSec 10 -Raw
    if ($r.ok -and $r.bytes) {
        Set-PodeHeader -Name 'Cache-Control' -Value 'no-store'
        Write-PodeTextResponse -Bytes $r.bytes -ContentType 'image/png'
    }
    else {
        Write-PodeJsonResponse -StatusCode 502 -Value @{ success = $false; error = $r.error }
    }
}
