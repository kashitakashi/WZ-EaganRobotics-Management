{
    . ([scriptblock]::Create($using:SysCommonCode))
    $result = Lock-PodeObject -Name 'SystemGitLock' -Return -ScriptBlock {
        $inside = Invoke-SysGit -GitArgs @('rev-parse', '--is-inside-work-tree')
        if (-not $inside.ok) {
            return @{ success = $false; error = "This server folder is not a git checkout, or git is not installed.`n$($inside.output)" }
        }
        $branch = (Invoke-SysGit -GitArgs @('rev-parse', '--abbrev-ref', 'HEAD')).stdout.Trim()
        $head = Invoke-SysGit -GitArgs @('log', '-1', '--date=format:%Y-%m-%d %H:%M', '--pretty=format:%H%x1f%h%x1f%an%x1f%ad%x1f%s')
        $commit = $null
        if ($head.ok) {
            $f = $head.stdout -split [char]0x1f
            $commit = @{ hash = $f[0]; short = $f[1]; author = $f[2]; date = $f[3]; subject = $f[4] }
        }
        $upstream = ''
        $ahead = 0; $behind = 0
        $up = Invoke-SysGit -GitArgs @('rev-parse', '--abbrev-ref', '--symbolic-full-name', '@{u}')
        if ($up.ok) {
            $upstream = $up.stdout.Trim()
            $counts = Invoke-SysGit -GitArgs @('rev-list', '--left-right', '--count', 'HEAD...@{u}')
            if ($counts.ok) {
                $n = $counts.stdout.Trim() -split '\s+'
                $ahead = [int]$n[0]; $behind = [int]$n[1]
            }
        }
        $remoteUrl = ''
        $remoteName = if ($upstream -match '^([^/]+)/') { $Matches[1] } else { 'origin' }
        $url = Invoke-SysGit -GitArgs @('remote', 'get-url', $remoteName)
        if ($url.ok) { $remoteUrl = Get-SysSafeUrl $url.stdout.Trim() }
        $lastFetch = ''
        $fh = Join-Path (Get-PodeServerPath) '.git/FETCH_HEAD'
        if (Test-Path $fh) { $lastFetch = (Get-Item $fh).LastWriteTime.ToString('o') }

        return @{
            success   = $true
            branch    = $branch
            detached  = ($branch -eq 'HEAD')
            commit    = $commit
            upstream  = $upstream
            ahead     = $ahead
            behind    = $behind
            remoteUrl = $remoteUrl
            lastFetch = $lastFetch
            changes   = @(Get-SysChanges)
            branches  = (Get-SysBranches)
        }
    }
    Write-PodeJsonResponse -Value $result -Depth 5
}
