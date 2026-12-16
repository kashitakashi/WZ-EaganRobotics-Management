{
    # Makes a source from sources.json available: adds it as a git remote named after its id
    # (only if no remote points at that repo yet), then fetches it so its branches show up.
    # Only URLs from sources.json are ever added; the browser sends just the source id.
    . ([scriptblock]::Create($using:SysCommonCode))
    $srcJson = $using:SysSourcesJson
    if (-not (Test-SysConfirm 'source')) { return }
    $id = ([string]$WebEvent.Data.id).Trim()

    $r = Lock-PodeObject -Name 'SystemGitLock' -Return -ScriptBlock {
        $src = Get-SysSources $srcJson | Where-Object { $_.id -eq $id } | Select-Object -First 1
        if (-not $src) {
            return [pscustomobject]@{ ok = $false; code = 404; output = 'Unknown source' }
        }
        $log = @()
        $remote = $src.remote
        if (-not $remote) {
            if ((Get-SysRemotes).Contains($src.id)) {
                return [pscustomobject]@{ ok = $false; code = 409; output = "A git remote named $($src.id) already points somewhere else. Fix it at the server's console." }
            }
            $add = Invoke-SysGit -GitArgs @('remote', 'add', $src.id, $src.url)
            if (-not $add.ok) { return $add }
            $remote = $src.id
            $log += "Added remote $remote -> $($src.url)"
        }
        $fetch = Invoke-SysGit -GitArgs @('fetch', '--prune', $remote) -TimeoutSec 120
        $log += if ($fetch.output) { $fetch.output } else { "Fetched $remote" }
        [pscustomobject]@{ ok = $fetch.ok; code = $fetch.code; output = ($log -join "`n"); remote = $remote }
    }
    $status = if ($r.ok) { 200 } elseif ($r.code -in 404, 409) { $r.code } else { 500 }
    Write-PodeJsonResponse -StatusCode $status -Value @{ success = $r.ok; output = $r.output; error = $(if (-not $r.ok) { $r.output }); remote = $r.remote }
}
