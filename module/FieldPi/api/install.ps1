{
    # State of the newest install: none, running, ok or failed
    . ./module/FieldPi/FieldPi-Common.ps1
    Write-PodeJsonResponse -Value @{ success = $true; install = (Get-FPInstall) }
}
