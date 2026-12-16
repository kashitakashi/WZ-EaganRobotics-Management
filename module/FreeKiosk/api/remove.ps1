{
    . ./module/FreeKiosk/FreeKiosk-Common.ps1
    $id = [string]$WebEvent.Parameters['id']
    $found = Lock-PodeObject -Name 'FreeKioskLock' -Return -ScriptBlock {
        $kiosks = @(Get-FKKiosks)
        $left = @($kiosks | Where-Object { $_.id -ne $id })
        if ($left.Count -ne $kiosks.Count) {
            Save-FKKiosks -Kiosks $left
            return $true
        }
        return $false
    }
    if (-not $found) {
        Write-PodeJsonResponse -StatusCode 404 -Value @{ success = $false; error = 'Unknown kiosk' }
        return
    }
    Write-PodeJsonResponse -Value @{ success = $true }
}
