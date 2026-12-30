{
    . ./module/FieldPi/FieldPi-Common.ps1
    # no keys in here
    $pis = @(Get-FPList | ForEach-Object { [ordered]@{ id = $_.id; name = $_.name; host = $_.host; port = $_.port } })
    Write-PodeJsonResponse -Value @{ success = $true; pis = $pis }
}
