{
    # Switches to a branch that already exists, locally or on a remote.
    # The name is only used when it exactly matches a listed branch.
    . ([scriptblock]::Create($using:SysCommonCode))
    if (-not (Test-SysConfirm 'switch')) { return }
    $want = ([string]$WebEvent.Data.branch).Trim()

    $r = Lock-PodeObject -Name 'SystemGitLock' -Return -ScriptBlock {
        $b = Get-SysBranches
        $gitArgs = $null
        if ($b.local -contains $want) {
            $gitArgs = @('switch', '--', $want)
        } elseif ($b.remote -contains $want) {
            # origin/feature -> local "feature" tracking it, or the existing local one
            $short = $want.Substring($want.IndexOf('/') + 1)
            if ($b.local -contains $short) { $gitArgs = @('switch', '--', $short) }
            else { $gitArgs = @('switch', '--track', $want) }
        } else {
            return [pscustomobject]@{ ok = $false; code = 404; output = 'Unknown branch. Fetch, then pick one from the list.' }
        }
        $changes = @(Get-SysChanges)
        if ($changes.Count -gt 0) {
            return [pscustomobject]@{ ok = $false; code = 409; output = "The server has $($changes.Count) changed file(s). Commit or discard them at the server before switching branch.`n$($changes -join "`n")" }
        }
        Invoke-SysGit -GitArgs $gitArgs
    }
    $status = if ($r.ok) { 200 } elseif ($r.code -in 404, 409) { $r.code } else { 500 }
    Write-PodeJsonResponse -StatusCode $status -Value @{ success = $r.ok; output = $r.output; error = $(if (-not $r.ok) { $r.output }); restartNeeded = $r.ok }
}
