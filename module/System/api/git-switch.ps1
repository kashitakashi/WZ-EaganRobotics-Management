{
    # Switches to a branch that already exists, locally or on a remote (any source).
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
            # A local branch already tracking it: use that one.
            $existing = $b.tracking.Keys | Where-Object { $b.tracking[$_] -eq $want } | Select-Object -First 1
            if ($existing) {
                $gitArgs = @('switch', '--', $existing)
            } else {
                # New local branch. kashitakashi/alpha and test2220/alpha both end in "alpha",
                # so when "alpha" is taken by another source the new one is "<remote>-alpha".
                $remoteName = (Get-SysRemotes).Keys | Where-Object { $want.StartsWith("$_/") } |
                    Sort-Object Length -Descending | Select-Object -First 1
                $short = $want.Substring($remoteName.Length + 1)
                $localName = if ($b.local -contains $short) { "$remoteName-$short" } else { $short }
                if ($b.local -contains $localName) {
                    return [pscustomobject]@{ ok = $false; code = 409; output = "A local branch named $localName already exists and tracks something else. Sort it out at the server's console." }
                }
                $gitArgs = @('switch', '-c', $localName, '--track', $want)
            }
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
