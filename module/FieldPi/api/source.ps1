{
    # Where the Pi programs come from, and this server's public deploy key ('' if there is none)
    . ./module/FieldPi/FieldPi-Common.ps1
    . ./module/FieldPi/FieldPi-Package.ps1
    try { $source = Get-FPSource } catch { Write-FPError 500 'module/FieldPi/source.json is not valid'; return }
    Write-PodeJsonResponse -Value @{ success = $true; repo = $source.repo; branch = $source.branch; publicKey = (Get-FPPublicKey) }
}
