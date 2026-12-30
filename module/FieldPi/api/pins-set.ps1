{
    # Sends a new pin list to a Pi. The Pi checks it, answers straight away and applies it in
    # the background; the page then follows "apply" in GET /api/fieldpi/:id/pins.
    . ./module/FieldPi/FieldPi-Common.ps1
    if (-not (Test-ESRequestKey)) { return }
    $pi = Get-FPFromRequest
    if (-not $pi) { return }
    if (-not (Test-FPMatchAllows)) { return }

    $body = @{ rev = [string]$WebEvent.Data.rev; pins = $WebEvent.Data.pins }
    if ($WebEvent.Data.settings) {
        # The button program needs this server's E-stop key, so nobody has to type it on the Pi
        $body.settings = @{
            server = [string]$WebEvent.Data.settings.server
            device = [string]$WebEvent.Data.settings.device
            key    = Get-ESKey
        }
    }
    $r = Invoke-FPApi -Pi $pi -Path '/api/pins' -Body $body
    if ($r.error) { Write-FPError $r.code $r.error; return }
    Write-WZLog "Field Pi '$($pi.name)': new pins sent, from $($WebEvent.Request.RemoteEndPoint.Address)" -Level Warning -Source 'fieldpi'
    Write-PodeJsonResponse -StatusCode 202 -Value @{ success = $true }
}
