# Shared helpers for the System module. routes.ps1 reads this file once at startup and each
# api/*.ps1 runs it with: . ([scriptblock]::Create($using:SysCommonCode))

# Exit code server.ps1 returns when a restart was asked for. start-server.ps1 starts the
# server again when it sees this code. Keep the two files in step if you change it.
$SysRestartExitCode = 3
$SysExitFile = './data/.server-exit'

# Runs git with a fixed argument list in the server folder. No shell is involved, so
# nothing in the arguments is ever read as a command. Returns ok, code, output.
function Invoke-SysGit {
    param(
        [Parameter(Mandatory)] [string[]] $GitArgs,
        [int] $TimeoutSec = 60
    )
    $psi = [System.Diagnostics.ProcessStartInfo]::new('git')
    $psi.WorkingDirectory = (Get-PodeServerPath)
    foreach ($a in $GitArgs) { $psi.ArgumentList.Add($a) }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    # Never wait on a password prompt: a page request has nobody to answer it.
    $psi.Environment['GIT_TERMINAL_PROMPT'] = '0'
    $psi.Environment['GCM_INTERACTIVE'] = 'never'
    $psi.Environment['LC_ALL'] = 'C'
    try {
        $p = [System.Diagnostics.Process]::Start($psi)
    } catch {
        return [pscustomobject]@{ ok = $false; code = -1; output = "git could not be started: $($_.Exception.Message)" }
    }
    $p.StandardInput.Close()
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutSec * 1000)) {
        try { $p.Kill($true) } catch { }
        return [pscustomobject]@{ ok = $false; code = -1; output = "git $($GitArgs[0]) took longer than $TimeoutSec seconds and was stopped" }
    }
    $p.WaitForExit()
    $out = $outTask.Result
    $err = $errTask.Result
    $text = (@($out.TrimEnd(), $err.TrimEnd()) | Where-Object { $_ }) -join "`n"
    return [pscustomobject]@{ ok = ($p.ExitCode -eq 0); code = $p.ExitCode; output = $text; stdout = $out }
}

function Get-SysLines([string]$text) {
    if ([string]::IsNullOrEmpty($text)) { return @() }
    return @($text -split "`r?`n" | Where-Object { $_ -ne '' })
}

# Local branches and remote-tracking branches, for the branch picker and to check a switch request.
function Get-SysBranches {
    $r = Invoke-SysGit -GitArgs @('for-each-ref', '--format=%(refname)', 'refs/heads', 'refs/remotes')
    $local = [System.Collections.Generic.List[string]]::new()
    $remote = [System.Collections.Generic.List[string]]::new()
    if ($r.ok) {
        foreach ($ref in Get-SysLines $r.stdout) {
            if ($ref.StartsWith('refs/heads/')) { $local.Add($ref.Substring(11)) }
            elseif ($ref.StartsWith('refs/remotes/') -and -not $ref.EndsWith('/HEAD')) { $remote.Add($ref.Substring(13)) }
        }
    }
    return [pscustomobject]@{ local = @($local); remote = @($remote) }
}

# Tracked files with changes (untracked files such as ./data are left out).
function Get-SysChanges {
    $r = Invoke-SysGit -GitArgs @('status', '--porcelain=v1', '--untracked-files=no')
    if (-not $r.ok) { return @() }
    return @(Get-SysLines $r.stdout)
}

# Removes any user name or token from a remote URL before it is shown on the page.
function Get-SysSafeUrl([string]$url) {
    return ($url -replace '://[^/@]+@', '://')
}

# The page sends { confirm: "<action>" } so a stray request, or a plain link or form
# from another site, cannot pull, switch, restart or shut down the server.
function Test-SysConfirm([string]$action) {
    $isJson = ([string]$WebEvent.ContentType) -like 'application/json*'
    if ($isJson -and ([string]$WebEvent.Data.confirm) -eq $action) { return $true }
    Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = "Not confirmed. Send JSON { confirm: '$action' }." }
    return $false
}

# Saves Pode state and drops the FMS socket before the server goes down, as /pode/reload does.
function Save-SysServerState {
    if (!(Test-Path ./data/)) { New-Item -ItemType Directory -Path ./data | Out-Null }
    Lock-PodeObject -ScriptBlock { Save-PodeState -Path './data/state.json' }
    try { Disconnect-PodeWebSocket -Name 'CA' } catch { }
}

# True when start-server.ps1 started this server, so a full restart can happen.
function Test-SysSupervised { return ($env:WZ_SUPERVISOR -eq '1') }
