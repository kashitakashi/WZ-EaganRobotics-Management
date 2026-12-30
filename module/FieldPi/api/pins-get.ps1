{
    . ./module/FieldPi/FieldPi-Common.ps1
    $pi = Get-FPFromRequest
    if (-not $pi) { return }
    $r = Invoke-FPApi -Pi $pi -Path '/api/pins'
    if ($r.error) { Write-FPError $r.code $r.error; return }
    Write-PodeJsonResponse -Value ($r.data | ConvertTo-Json -Depth 6)
}
