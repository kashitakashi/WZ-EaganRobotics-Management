# Gets the programs that run on the Pis from GitHub (source.json), so an install always has the
# newest ones. Keeps a bare clone in data/. A private repo is read with a deploy key made here.
. ./module/System/System-Common.ps1

$FPClone = './data/rpi-networkgpio.git'
$FPRef = 'refs/heads/installed'    # the newest version this server downloaded
$FPDeployKey = './data/fieldpi_deploy_key'

function Get-FPSource {
    $source = Get-Content './module/FieldPi/source.json' -Raw | ConvertFrom-Json -ErrorAction Stop
    # with a deploy key GitHub is read over SSH. Https stays the second try, for a public repo.
    $urls = @([string]$source.url)
    $repo = [regex]::Match($source.url, '^https://github\.com/([\w.-]+/[\w.-]+?)(\.git)?/?$').Groups[1].Value
    if ($repo -and (Test-Path $FPDeployKey)) { $urls = @("git@github.com:$repo.git") + $urls }
    return @{ urls = $urls; branch = [string]$source.branch; repo = $repo }
}

function Get-FPPublicKey {
    if (Test-Path "$FPDeployKey.pub") { return (Get-Content "$FPDeployKey.pub" -Raw).Trim() }
    return ''
}

# Makes the deploy key if there is none yet. Returns '' or what went wrong.
function New-FPDeployKey {
    if ((Test-Path $FPDeployKey) -and (Test-Path "$FPDeployKey.pub")) { return '' }
    Remove-Item $FPDeployKey, "$FPDeployKey.pub" -Force -ErrorAction Ignore
    $run = Invoke-SysProcess -FileName 'ssh-keygen' -ArgumentList @('-q', '-t', 'ed25519', '-N', '', '-C', 'wz-management-server', '-f', $FPDeployKey) -TimeoutSec 10
    if ($run.ok) { return '' }
    if ($run.code -eq -1) { return 'This server has no ssh-keygen program. Run "apt install openssh-client" on it.' }
    return "Could not make the key: $($run.output)"
}

# --git-dir is always given: without it, git could act on the server's own repo when the clone is damaged
function Invoke-FPGit {
    param([string[]]$GitArgs, [int]$TimeoutSec = 60)
    $data = (Resolve-Path './data').Path
    # GitHub's own host key comes with this module, so nobody can pose as it. Only that key type is
    # asked for, because ssh would accept an unknown key of another type.
    $hosts = "$data/fieldpi_git_known_hosts $((Resolve-Path './module/FieldPi/github_known_hosts').Path)"
    $ssh = "ssh -F /dev/null -oBatchMode=yes -oConnectTimeout=10 -oHostKeyAlgorithms=ssh-ed25519 -oStrictHostKeyChecking=accept-new '-oUserKnownHostsFile=$hosts'"
    if (Test-Path $FPDeployKey) { $ssh += " -oIdentitiesOnly=yes -i '$data/fieldpi_deploy_key'" }
    return Invoke-SysProcess -FileName 'git' -ArgumentList (@("--git-dir=$FPClone") + $GitArgs) -TimeoutSec $TimeoutSec -Environment @{
        GIT_TERMINAL_PROMPT = '0'; GCM_INTERACTIVE = 'never'; GIT_SSH_COMMAND = $ssh
    }
}

function Get-FPGitProblem {
    param([string]$Output, [string]$Repo)
    if ($Output -match 'could not read Username|Authentication failed|not found|Permission denied') {
        if (Test-Path $FPDeployKey) { return "GitHub did not let this server read $Repo. Check that its deploy key was added there." }
        return "GitHub did not let this server read $Repo. Create a deploy key on the Field Pis page and add it there."
    }
    $last = @(Get-SysLines $Output | Where-Object { $_ -match '^(fatal|error|ssh):' })[0]
    if (-not $last) { $last = @(Get-SysLines $Output)[-1] }
    return "Could not reach ${Repo}: $(([string]$last).TrimEnd('.'))."
}

# Tries each address until one works. Returns '' or the first problem.
function Invoke-FPRemote {
    param([scriptblock]$GitArgs, [int]$TimeoutSec)
    try { $source = Get-FPSource } catch { return 'module/FieldPi/source.json is not valid.' }
    $problem = ''
    foreach ($url in $source.urls) {
        $run = Invoke-FPGit -GitArgs (& $GitArgs $url $source.branch) -TimeoutSec $TimeoutSec
        if ($run.ok) { return '' }
        if (-not $problem) { $problem = Get-FPGitProblem $run.output $(if ($source.repo) { $source.repo } else { 'the source repo' }) }
    }
    return $problem
}

function Test-FPSource {
    return Invoke-FPRemote -TimeoutSec 15 -GitArgs { param($url, $branch) 'ls-remote', '-q', '--exit-code', '--', $url, "refs/heads/$branch" }
}

# Downloads the newest version. Returns '' or what went wrong.
function Update-FPClone {
    if (-not (Invoke-FPGit @('rev-parse', '--git-dir')).ok) {
        Remove-Item $FPClone -Recurse -Force -ErrorAction Ignore    # none yet, or damaged
        $run = Invoke-FPGit @('init', '-q', '--bare')
        if (-not $run.ok) { return "Could not make the clone in data: $($run.output)" }
    }
    # left behind if an earlier download was cut off
    Remove-Item "$FPClone/shallow.lock" -Force -ErrorAction Ignore
    return Invoke-FPRemote -TimeoutSec 90 -GitArgs { param($url, $branch) 'fetch', '-q', '--no-tags', '--depth', '1', '--', $url, "+refs/heads/${branch}:$FPRef" }
}

# Puts the programs in $Folder. Tries GitHub, then the last download, then the copy in pi/.
# Returns @{ version; note }, where note says why it is not the newest version.
function Export-FPPackage {
    param([string]$Folder)
    $problem = Update-FPClone
    $sha = (Invoke-FPGit @('rev-parse', '--verify', '-q', "$FPRef^{commit}")).stdout.Trim()
    if ($sha) {
        $tar = "$Folder.tar"
        try {
            $null = New-Item -ItemType Directory -Path $Folder -Force
            if ((Invoke-FPGit @('archive', '--format=tar', '-o', $tar, $sha)).ok) {
                tar -xf $tar -C $Folder
                if ($LASTEXITCODE -eq 0 -and (Test-Path "$Folder/install-services.sh") -and (Test-Path "$Folder/manager/main.py")) {
                    $version = $sha.Substring(0, 7)
                    return @{ version = $version; note = $(if ($problem) { "$problem Used version $version, downloaded earlier." } else { '' }) }
                }
            }
            if (-not $problem) { $problem = 'The downloaded version has no pin manager in it.' }
        }
        finally { Remove-Item $tar -Force -ErrorAction Ignore }
        Remove-Item $Folder -Recurse -Force -ErrorAction Ignore
    }
    Copy-Item './module/FieldPi/pi' $Folder -Recurse -ErrorAction Stop
    return @{ version = 'built-in'; note = "$problem Used the copy that comes with this server, which may be older." }
}
