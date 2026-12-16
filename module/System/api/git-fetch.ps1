{
    # Fetch only downloads; it never changes the running code, so it needs no confirm.
    . ([scriptblock]::Create($using:SysCommonCode))
    $r = Lock-PodeObject -Name 'SystemGitLock' -Return -ScriptBlock {
        Invoke-SysGit -GitArgs @('fetch', '--all', '--prune') -TimeoutSec 120
    }
    $out = if ($r.output) { $r.output } else { 'Up to date' }
    Write-PodeJsonResponse -StatusCode $(if ($r.ok) { 200 } else { 500 }) -Value @{ success = $r.ok; output = $out; error = $(if (-not $r.ok) { $out }) }
}
