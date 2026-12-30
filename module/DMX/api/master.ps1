{
    . ./module/DMX/Dmx-Common.ps1
    $d = $WebEvent.Data
    try {
        if ($null -ne $d.master) { [WzDmxEngine]::Master = (Get-DmxNumber $d.master 0 100 'Master') / 100 }
        if ($null -ne $d.blackout) { [WzDmxEngine]::Blackout = [string]$d.blackout -eq 'true' }
        Write-PodeJsonResponse -Value @{ success = $true }
    }
    catch { Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = $_.Exception.Message } }
}
