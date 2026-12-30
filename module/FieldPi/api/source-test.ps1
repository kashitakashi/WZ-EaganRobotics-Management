{
    # Checks that this server can read the repo with the Pi programs. Downloads nothing.
    . ./module/FieldPi/FieldPi-Common.ps1
    if (-not (Test-ESRequestKey)) { return }
    . ./module/FieldPi/FieldPi-Package.ps1
    # shares its lock with SSH logins, so that together they hold one thread at most
    try { Enter-PodeLockable -Name 'FieldPiLogin' -Timeout 0 }
    catch { Write-FPError 503 'Busy with another Pi or check, try again'; return }
    try { $problem = Test-FPSource }
    finally { Exit-PodeLockable -Name 'FieldPiLogin' }
    if ($problem) { Write-FPError 502 $problem; return }
    Write-PodeJsonResponse -Value @{ success = $true }
}
