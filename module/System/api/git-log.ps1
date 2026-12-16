{
    . ([scriptblock]::Create($using:SysCommonCode))
    $r = Invoke-SysGit -GitArgs @('log', '-n', '20', '--date=format:%Y-%m-%d %H:%M', '--pretty=format:%h%x1f%an%x1f%ad%x1f%s')
    if (-not $r.ok) {
        Write-PodeJsonResponse -StatusCode 500 -Value @{ success = $false; error = $r.output }
        return
    }
    $commits = foreach ($line in Get-SysLines $r.stdout) {
        $f = $line -split [char]0x1f
        @{ short = $f[0]; author = $f[1]; date = $f[2]; subject = $f[3] }
    }
    Write-PodeJsonResponse -Value @{ success = $true; commits = @($commits) } -Depth 4
}
