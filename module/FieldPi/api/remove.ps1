{
    # Forgets a Pi on this server. The Pi itself keeps running as it is.
    . ./module/FieldPi/FieldPi-Common.ps1
    if (-not (Test-ESRequestKey)) { return }
    $pi = Get-FPFromRequest
    if (-not $pi) { return }
    Lock-PodeObject -Name 'FieldPiLock' -ScriptBlock { Save-FPList @(Get-FPList | Where-Object { $_.id -ne $pi.id }) }
    Write-WZLog "Field Pi '$($pi.name)' removed from the list" -Source 'fieldpi'
    Write-PodeJsonResponse -Value @{ success = $true }
}
