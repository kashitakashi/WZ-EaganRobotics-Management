{
    # Send one action to every registered kiosk (or to the ids listed in "ids").
    . ./module/FreeKiosk/FreeKiosk-Common.ps1
    $d = $WebEvent.Data
    try { $cmd = Get-FKCommand -Action ([string]$d.action) -Data $d }
    catch {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = $_.Exception.Message }
        return
    }
    $kiosks = @(Get-FKKiosks)
    $ids = @($d.ids | Where-Object { $_ })
    if ($ids.Count -gt 0) { $kiosks = @($kiosks | Where-Object { $ids -contains $_.id }) }

    $results = foreach ($k in $kiosks) {
        $r = Invoke-FKApi -Kiosk $k -Method $cmd.Method -Path $cmd.Path -Body $cmd.Body -TimeoutSec 4
        [ordered]@{ id = $k.id; name = $k.name; success = $r.ok; error = $r.error }
    }
    $results = @($results)
    Write-PodeJsonResponse -Depth 5 -Value @{
        success = (@($results | Where-Object { -not $_.success }).Count -eq 0)
        action  = [string]$d.action
        results = $results
    }
}
