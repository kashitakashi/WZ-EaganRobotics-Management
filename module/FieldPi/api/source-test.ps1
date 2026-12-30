{
    # Checks that this server can read the repo with the Pi programs. Downloads nothing.
    . ./module/FieldPi/FieldPi-Common.ps1
    if (-not (Test-ESRequestKey)) { return }
    . ./module/FieldPi/FieldPi-Package.ps1
    # one at a time, because a test can hold a thread for a while
    try { Enter-PodeLockable -Name 'FieldPiSource' -Timeout 0 }
    catch { Write-FPError 409 'Another check is still running'; return }
    try { $problem = Test-FPSource }
    finally { Exit-PodeLockable -Name 'FieldPiSource' }
    if ($problem) { Write-FPError 502 $problem; return }
    Write-PodeJsonResponse -Value @{ success = $true }
}
