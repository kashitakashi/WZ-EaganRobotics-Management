{
    . ./module/FreeKiosk/FreeKiosk-Common.ps1
    $kiosks = @(Get-FKKiosks | ForEach-Object { ConvertTo-FKPublic $_ })
    Write-PodeJsonResponse -Value @{ success = $true; kiosks = $kiosks } -Depth 5
}
