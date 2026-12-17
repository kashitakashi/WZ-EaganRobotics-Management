# Shared helpers for the System module. routes.ps1 reads this file once at startup and each
# api/*.ps1 runs it with: . ([scriptblock]::Create($using:SysCommonCode))

# Exit code server.ps1 returns when a restart was asked for. start-server.ps1 starts the
# server again when it sees this code. Keep the two files in step if you change it.
$SysRestartExitCode = 3
$SysExitFile = './data/.server-exit'

# Runs a program with a fixed argument list in the server folder. No shell is involved, so
# nothing in the arguments is ever read as a command. Returns ok, code, output, stdout.
function Invoke-SysProcess {
    param(
        [Parameter(Mandatory)] [string] $FileName,
        [string[]] $ArgumentList = @(),
        [int] $TimeoutSec = 60,
        [hashtable] $Environment = @{}
    )
    $psi = [System.Diagnostics.ProcessStartInfo]::new($FileName)
    $psi.WorkingDirectory = (Get-PodeServerPath)
    foreach ($a in $ArgumentList) { $psi.ArgumentList.Add($a) }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    $psi.Environment['LC_ALL'] = 'C'
    foreach ($k in $Environment.Keys) { $psi.Environment[$k] = $Environment[$k] }
    try {
        $p = [System.Diagnostics.Process]::Start($psi)
    } catch {
        return [pscustomobject]@{ ok = $false; code = -1; output = "$FileName could not be started: $($_.Exception.Message)"; stdout = '' }
    }
    $p.StandardInput.Close()
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutSec * 1000)) {
        try { $p.Kill($true) } catch { }
        return [pscustomobject]@{ ok = $false; code = -1; output = "$FileName $($ArgumentList[0]) took longer than $TimeoutSec seconds and was stopped"; stdout = '' }
    }
    $p.WaitForExit()
    $out = $outTask.Result
    $err = $errTask.Result
    $text = (@($out.TrimEnd(), $err.TrimEnd()) | Where-Object { $_ }) -join "`n"
    return [pscustomobject]@{ ok = ($p.ExitCode -eq 0); code = $p.ExitCode; output = $text; stdout = $out }
}

# Runs git with a fixed argument list in the server folder.
function Invoke-SysGit {
    param(
        [Parameter(Mandatory)] [string[]] $GitArgs,
        [int] $TimeoutSec = 60
    )
    # Never wait on a password prompt: a page request has nobody to answer it.
    return Invoke-SysProcess -FileName 'git' -ArgumentList $GitArgs -TimeoutSec $TimeoutSec -Environment @{ GIT_TERMINAL_PROMPT = '0'; GCM_INTERACTIVE = 'never' }
}

function Get-SysLines([string]$text) {
    if ([string]::IsNullOrEmpty($text)) { return @() }
    return @($text -split "`r?`n" | Where-Object { $_ -ne '' })
}

# Local branches (with the remote branch each one tracks) and remote-tracking branches.
function Get-SysBranches {
    $r = Invoke-SysGit -GitArgs @('for-each-ref', '--format=%(refname)%1f%(upstream:short)', 'refs/heads', 'refs/remotes')
    $local = [System.Collections.Generic.List[string]]::new()
    $remote = [System.Collections.Generic.List[string]]::new()
    $tracking = @{}
    if ($r.ok) {
        foreach ($line in Get-SysLines $r.stdout) {
            $ref, $up = $line -split [char]0x1f
            if ($ref.StartsWith('refs/heads/')) {
                $name = $ref.Substring(11)
                $local.Add($name)
                if ($up) { $tracking[$name] = $up }
            }
            elseif ($ref.StartsWith('refs/remotes/') -and -not $ref.EndsWith('/HEAD')) { $remote.Add($ref.Substring(13)) }
        }
    }
    return [pscustomobject]@{ local = @($local); remote = @($remote); tracking = $tracking }
}

# Same repository whatever the URL form: https or ssh, with or without .git or a user name.
function ConvertTo-SysRepoKey([string]$url) {
    $u = ([string]$url).Trim().ToLowerInvariant()
    $u = $u -replace '^[a-z+]+://', '' -replace '^[^/@]+@', '' -replace '^([^/:]+):(?!\d)', '$1/'
    return ($u -replace '/+$', '' -replace '\.git$', '')
}

# Git remotes on this server: name and fetch URL.
function Get-SysRemotes {
    $r = Invoke-SysGit -GitArgs @('remote', '-v')
    $list = [ordered]@{}
    foreach ($line in Get-SysLines $r.stdout) {
        if ($line -match '^(\S+)\s+(\S+)\s+\(fetch\)$') { $list[$Matches[1]] = $Matches[2] }
    }
    return $list
}

# The code sources from sources.json, each with the git remote that points at it (if any).
# $SysSourcesJson is read once by routes.ps1 and passed in with $using.
function Get-SysSources([string]$SourcesJson) {
    $remotes = Get-SysRemotes
    $out = foreach ($s in @(($SourcesJson | ConvertFrom-Json).sources)) {
        $key = ConvertTo-SysRepoKey $s.url
        $remote = $null
        foreach ($name in $remotes.Keys) {
            if ((ConvertTo-SysRepoKey $remotes[$name]) -eq $key) { $remote = $name; break }
        }
        [pscustomobject]@{ id = [string]$s.id; label = [string]$s.label; channel = [string]$s.channel; url = [string]$s.url; remote = $remote }
    }
    return @($out)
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

# True when start-server.ps1 or the system service started this server, so a full restart can happen.
function Test-SysSupervised { return ($env:WZ_SUPERVISOR -eq '1') }

# ---- System service (systemd) ------------------------------------------------------------
# The page can install deploy/systemd/wz-server.service so the server starts at boot.
# routes.ps1 reads that file once and passes it in as $SysServiceTemplate.
$SysServiceName = 'wz-server.service'
$SysServiceUnitPath = '/etc/systemd/system/wz-server.service'

# True when this process was started by the wz-server service (the unit sets WZ_SERVICE).
function Test-SysUnderService { return ($env:WZ_SERVICE -eq 'wz-server') }

function Invoke-SysSystemctl([string[]]$SysArgs) {
    return Invoke-SysProcess -FileName 'systemctl' -ArgumentList $SysArgs -TimeoutSec 30
}

# Why the service cannot be installed here, or $null when it can.
function Get-SysServiceBlocker {
    if (-not $IsLinux) { return 'The system service is only for Linux (the LXC container).' }
    if (-not (Test-Path '/run/systemd/system')) { return 'This machine is not running systemd.' }
    $id = Invoke-SysProcess -FileName 'id' -ArgumentList @('-u')
    if (-not $id.ok -or $id.stdout.Trim() -ne '0') { return 'The server is not running as root, so it cannot write to /etc/systemd/system.' }
    return $null
}

# The unit file for this server: the repo's template with WorkingDirectory and ExecStart
# pointed at the folder this server runs from and the pwsh that is running it.
function New-SysServiceUnit([string]$Template) {
    $dir = (Get-PodeServerPath).TrimEnd('/')
    $pwsh = (Get-Process -Id $PID).Path
    foreach ($p in @($dir, $pwsh)) {
        # systemd reads % as a specifier and treats quotes and backslashes specially.
        if ($p -match '[%"\\\r\n]') { throw "The path '$p' has characters a systemd unit cannot hold. Install the service by hand (deploy/systemd/README.md)." }
    }
    function Quote([string]$v) { if ($v -match '\s') { return '"' + $v + '"' } return $v }
    $script = Quote ($dir + '/server.ps1')
    $unit = ($Template -replace "`r`n", "`n")
    $unit = $unit -replace '(?m)^WorkingDirectory=.*$', "WorkingDirectory=$dir"
    $unit = $unit -replace '(?m)^ExecStart=.*$', "ExecStart=$(Quote $pwsh) -NoProfile -NonInteractive -File $script"
    return $unit
}

# What the page shows about the service.
function Get-SysServiceStatus([string]$Template) {
    $blocker = Get-SysServiceBlocker
    $installed = Test-Path $SysServiceUnitPath
    $s = [ordered]@{
        canInstall   = ($null -eq $blocker)
        blocker      = $blocker
        unitPath     = $SysServiceUnitPath
        installed    = $installed
        upToDate     = $false
        enabled      = ''
        active       = ''
        underService = (Test-SysUnderService)
    }
    if ($installed -and $null -eq $blocker) {
        try {
            $current = (Get-Content -Path $SysServiceUnitPath -Raw) -replace "`r`n", "`n"
            $s.upToDate = ($current.TrimEnd() -eq (New-SysServiceUnit $Template).TrimEnd())
        } catch { }
        $s.enabled = (Invoke-SysSystemctl @('is-enabled', $SysServiceName)).stdout.Trim()
        $s.active = (Invoke-SysSystemctl @('is-active', $SysServiceName)).stdout.Trim()
    }
    return $s
}

# systemctl enable or disable for the service. Leaves the running server alone.
function Invoke-SysServiceToggle([ValidateSet('enable', 'disable')][string]$Action) {
    $blocker = Get-SysServiceBlocker
    if ($blocker) { return [pscustomobject]@{ ok = $false; output = $blocker } }
    if (-not (Test-Path $SysServiceUnitPath)) { return [pscustomobject]@{ ok = $false; output = 'The service is not installed.' } }
    $r = Lock-PodeObject -Name 'SystemGitLock' -Return -ScriptBlock { Invoke-SysSystemctl @($Action, $SysServiceName) }
    return [pscustomobject]@{ ok = $r.ok; output = "systemctl $Action $SysServiceName" + $(if ($r.output) { "`n$($r.output)" }) }
}
