{
    # Fast-forward only: never makes a merge commit or opens an editor on the server.
    . ([scriptblock]::Create($using:SysCommonCode))
    if (-not (Test-SysConfirm 'pull')) { return }
    $r = Lock-PodeObject -Name 'SystemGitLock' -Return -ScriptBlock {
        Invoke-SysGit -GitArgs @('pull', '--ff-only') -TimeoutSec 120
    }
    $out = $r.output
    if (-not $r.ok -and $out -match 'Not possible to fast-forward|diverg') {
        $out += "`n`nThis server's branch has commits the remote does not. Sort it out at the server's console."
    }
    Write-PodeJsonResponse -StatusCode $(if ($r.ok) { 200 } else { 500 }) -Value @{ success = $r.ok; output = $out; error = $(if (-not $r.ok) { $out }); restartNeeded = $r.ok -and ($out -notmatch 'Already up to date') }
}
