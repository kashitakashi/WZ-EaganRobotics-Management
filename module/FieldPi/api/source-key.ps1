{
    # Makes the deploy key, or answers with the one there is. The private half never leaves the server.
    . ./module/FieldPi/FieldPi-Common.ps1
    if (-not (Test-ESRequestKey)) { return }
    . ./module/FieldPi/FieldPi-Package.ps1
    $problem = Lock-PodeObject -Name 'FieldPiLock' -Return -ScriptBlock { New-FPDeployKey }
    if ($problem) { Write-FPError 500 $problem; return }
    Write-WZLog 'Deploy key for the Pi programs is ready' -Source 'fieldpi'
    Write-PodeJsonResponse -Value @{ success = $true; publicKey = (Get-FPPublicKey) }
}
