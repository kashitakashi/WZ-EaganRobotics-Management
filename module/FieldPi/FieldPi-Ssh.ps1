# Logs in to a Pi over SSH to read its manager key, and installs the Pi services if they are missing.
# Needs OpenSSH 8.4 or newer on this server. The login is used once and never saved or logged.

$FPKnownHosts = './data/fieldpi_known_hosts'

# Both scripts run on the Pi with the password as the first line of stdin, for sudo. Printf is
# built into sh, so the password is in no process list.
$FPAsRoot = @'
IFS= read -r pw
root() {
    if [ "$(id -u)" = 0 ]; then "$@"
    elif sudo -n true 2>/dev/null; then sudo -n "$@"
    else printf "%s\n" "$pw" | sudo -S -p "" "$@"; fi
}

'@

# The marker separates the key from anything a login script prints.
$FPKeyScript = $FPAsRoot + @'
unit() { systemctl show -p "$1" --value "$2" 2>/dev/null; }
d=$(unit WorkingDirectory manager)
case "$d" in
    */manager) ;;
    *)
        for u in ledout sensorin estop estop-buttons; do
            [ -z "$(unit FragmentPath $u)" ] || [ "$(unit WorkingDirectory $u)" = "/opt/rpi-networkgpio/$u" ] || echo "WZOLD:$u"
        done
        exit 10 ;;
esac
k=$(root cat "$d/key")
[ -n "$k" ] || exit 11
if [ "$(unit ActiveState manager)" != active ]; then
    root systemctl enable --now manager > /dev/null 2>&1
    echo "WZSTARTED:"
fi
echo "WZKEY:$k"
'@

$FPInstallScript = $FPAsRoot + @'
t=$(mktemp -d) || exit 12
trap 'rm -rf "$t"' EXIT
tar -xzf - -C "$t" || exit 12
root true || exit 11
root sh "$t/pi-install.sh" "$t"
'@

# Runs a script on the Pi. Returns @{ exit; out } or @{ code; error; reason } and never throws.
function Invoke-FPSsh {
    param([string]$Address, [string]$User, [string]$Password, [string]$Script, [byte[]]$Payload, [int]$TimeoutSec)
    if ($IsWindows) { return @{ code = 501; error = 'SSH login only works when this server runs on Linux. Enter the key instead.' } }
    if (-not (Get-Command ssh -CommandType Application -ErrorAction Ignore)) {
        return @{ code = 501; error = 'This server has no ssh program. Run "apt install openssh-client" on it, or enter the key instead.' }
    }
    $proc = $null
    try {
        $psi = [System.Diagnostics.ProcessStartInfo]::new('ssh')
        $psi.WorkingDirectory = (Get-Location).Path
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $psi.RedirectStandardOutput = $psi.RedirectStandardError = $true
        $psi.Environment['SSH_ASKPASS'] = (Resolve-Path './module/FieldPi/askpass.sh').Path
        $psi.Environment['SSH_ASKPASS_REQUIRE'] = 'force'
        $psi.Environment['WZ_SSH_PASSWORD'] = $Password
        $psi.Environment['LC_ALL'] = 'C'
        $options = 'StrictHostKeyChecking=accept-new', "UserKnownHostsFile=$FPKnownHosts", 'GlobalKnownHostsFile=/dev/null',
            'ConnectTimeout=5', 'ServerAliveInterval=10', 'NumberOfPasswordPrompts=1', 'PubkeyAuthentication=no',
            'PreferredAuthentications=password,keyboard-interactive', 'LogLevel=ERROR'
        # the login shell may not be a plain sh, so the script goes to one
        $command = "exec sh -c '" + $Script.Replace("`r", '').Replace("'", "'\''") + "'"
        foreach ($a in @('-T', '-F', '/dev/null') + @($options | ForEach-Object { '-o'; $_ }) + @('-l', $User, '--', $Address, $command)) {
            $psi.ArgumentList.Add($a)
        }

        $proc = [System.Diagnostics.Process]::Start($psi)
        $out = $proc.StandardOutput.ReadToEndAsync()
        $err = $proc.StandardError.ReadToEndAsync()
        try {
            $stdin = $proc.StandardInput.BaseStream
            $line = [System.Text.Encoding]::UTF8.GetBytes("$Password`n")
            $stdin.Write($line, 0, $line.Length)
            if ($Payload) { $stdin.Write($Payload, 0, $Payload.Length) }
            $stdin.Close()
        }
        catch { }    # ssh may have quit already
        if (-not $proc.WaitForExit($TimeoutSec * 1000)) { return @{ code = 504; error = 'The Pi took too long to answer over SSH' } }

        $text = $err.GetAwaiter().GetResult()
        if ($proc.ExitCode -ne 255) { return @{ exit = $proc.ExitCode; out = $out.GetAwaiter().GetResult() } }
        if ($text -match 'IDENTIFICATION HAS CHANGED|Host key verification failed') {
            return @{ code = 409; reason = 'hostkey'; error = 'This address answers with a different SSH host key than before' }
        }
        # not 401, which this module uses for the E-stop key
        if ($text -match 'Permission denied') { return @{ code = 422; error = 'The Pi refused this username and password' } }
        $last = @($text -split "`n" | Where-Object { $_.Trim() })[-1]
        $why = if ($last) { ([string]$last).Trim().TrimEnd('.') } else { 'the connection was lost' }
        return @{ code = 502; error = "SSH to the Pi failed: $why" }
    }
    catch { return @{ code = 500; error = "Could not run ssh: $($_.Exception.Message)" } }
    finally {
        if ($proc) {
            if (-not $proc.HasExited) { try { $proc.Kill($true) } catch { } }
            $proc.Dispose()
        }
    }
}

function Get-FPKeyFromOutput {
    param([string]$Text)
    return [regex]::Match($Text, '(?m)^WZKEY:([!-~]{1,100})\r?$').Groups[1].Value
}

# Returns @{ key; started }, or @{ install = $true; old } when the Pi services are missing,
# or @{ code; error; reason }.
function Get-FPKeyOverSsh {
    param([string]$Address, [string]$User, [string]$Password, [bool]$NewHostKey)
    # one login at a time, without waiting: it can take a thread for several seconds
    try { Enter-PodeLockable -Name 'FieldPiLogin' -Timeout 0 }
    catch { return @{ code = 503; error = 'Busy logging in to a Pi, try again' } }
    try {
        if ($NewHostKey -and (Test-Path $FPKnownHosts)) { ssh-keygen -q -f $FPKnownHosts -R $Address *> $null }
        $run = Invoke-FPSsh -Address $Address -User $User -Password $Password -Script $FPKeyScript -TimeoutSec 15
        if ($run.error) { return $run }
        if ($run.exit -eq 10) {
            return @{ install = $true; old = @([regex]::Matches($run.out, '(?m)^WZOLD:([a-z-]+)\r?$') | ForEach-Object { $_.Groups[1].Value }) }
        }
        $key = Get-FPKeyFromOutput $run.out
        if ($run.exit -eq 0 -and $key) { return @{ key = $key; started = ($run.out -match '(?m)^WZSTARTED:') } }
        return @{ code = 502; error = 'Logged in, but could not read manager/key. This user needs sudo rights on the Pi.' }
    }
    finally { Exit-PodeLockable -Name 'FieldPiLogin' }
}

# Gets the newest programs (see FieldPi-Package.ps1), copies them to the Pi and installs them. Takes
# minutes if the Pi has to download packages. Returns @{ key; version; note } or @{ error; detail; note }.
function Install-FPServices {
    param([string]$Address, [string]$User, [string]$Password)
    $temp = Join-Path ([System.IO.Path]::GetTempPath()) "fieldpi-$([guid]::NewGuid().ToString('N'))"
    try {
        $null = New-Item -ItemType Directory -Path $temp -ErrorAction Stop
        $package = Export-FPPackage -Folder "$temp/pi"
        tar -czf "$temp/pi.tgz" -C ./module/FieldPi pi-install.sh -C $temp pi
        if ($LASTEXITCODE -ne 0) { return @{ error = 'This server could not pack the files for the Pi' } }
        $payload = [System.IO.File]::ReadAllBytes("$temp/pi.tgz")
    }
    finally { Remove-Item $temp -Recurse -Force -ErrorAction Ignore }

    $run = Invoke-FPSsh -Address $Address -User $User -Password $Password -Script $FPInstallScript -Payload $payload -TimeoutSec 1200
    if ($run.error) {
        return @{ error = "$($run.error). The install may still be running on the Pi. Wait a few minutes, then add it again." }
    }
    $key = Get-FPKeyFromOutput $run.out
    if ($run.exit -eq 0 -and $key) { return @{ key = $key; version = $package.version; note = $package.note } }
    switch ($run.exit) {
        11 { return @{ error = 'Logged in, but this user needs sudo rights on the Pi to install the services' } }
        12 { return @{ error = 'Could not copy the files to the Pi. Its SD card may be full or read-only.' } }
        13 { return @{ error = 'An install is already running on this Pi. Wait a few minutes, then add it again.' } }
    }
    return @{
        error  = 'The install failed on the Pi. A first install usually needs internet access there, to download Python packages. The full log is /var/log/fieldpi-install.log on the Pi.'
        detail = ([string]$run.out).Trim()
        note   = $package.note
    }
}
