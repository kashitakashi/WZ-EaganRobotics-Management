# Reads the manager key from a Pi over SSH, so nobody has to copy it by hand.
# Needs OpenSSH 8.4 or newer on this server. The login is used once and never saved or logged.

$FPKnownHosts = './data/fieldpi_known_hosts'

# Runs on the Pi. manager/key is readable by root only, so it may need sudo, with the same
# password on stdin. The marker separates the key from anything a login script prints.
$FPKeyScript = @'
d=$(systemctl show -p WorkingDirectory --value manager 2>/dev/null)
case "$d" in */manager) ;; *) exit 10 ;; esac
if [ "$(id -u)" = 0 ]; then k=$(cat "$d/key")
elif sudo -n true 2>/dev/null; then k=$(sudo -n cat "$d/key")
else k=$(sudo -S -p "" cat "$d/key"); fi
[ -n "$k" ] || exit 11
echo "WZKEY:$k"
'@

# Returns @{ key } or @{ code; error; reason } and never throws.
function Get-FPKeyOverSsh {
    param([string]$Address, [string]$User, [string]$Password, [bool]$NewHostKey)
    if ($IsWindows) { return @{ code = 501; error = 'SSH login only works when this server runs on Linux. Enter the key instead.' } }
    if (-not (Get-Command ssh -CommandType Application -ErrorAction Ignore)) {
        return @{ code = 501; error = 'This server has no ssh program. Run "apt install openssh-client" on it, or enter the key instead.' }
    }
    # one login at a time, without waiting: it can take a thread for several seconds
    try { Enter-PodeLockable -Name 'FieldPiLogin' -Timeout 0 }
    catch { return @{ code = 503; error = 'Busy logging in to a Pi, try again' } }
    $proc = $null
    try {
        if ($NewHostKey -and (Test-Path $FPKnownHosts)) { ssh-keygen -q -f $FPKnownHosts -R $Address *> $null }

        $psi = [System.Diagnostics.ProcessStartInfo]::new('ssh')
        $psi.WorkingDirectory = (Get-Location).Path
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $psi.RedirectStandardOutput = $psi.RedirectStandardError = $true
        $psi.Environment['SSH_ASKPASS'] = (Resolve-Path './module/FieldPi/askpass.sh').Path
        $psi.Environment['SSH_ASKPASS_REQUIRE'] = 'force'
        $psi.Environment['WZ_SSH_PASSWORD'] = $Password
        $psi.Environment['LC_ALL'] = 'C'
        $options = 'StrictHostKeyChecking=accept-new', "UserKnownHostsFile=$FPKnownHosts", 'GlobalKnownHostsFile=/dev/null',
            'ConnectTimeout=5', 'NumberOfPasswordPrompts=1', 'PubkeyAuthentication=no',
            'PreferredAuthentications=password,keyboard-interactive', 'LogLevel=ERROR'
        foreach ($a in @('-T', '-F', '/dev/null') + @($options | ForEach-Object { '-o'; $_ }) + @('-l', $User, '--', $Address, $FPKeyScript)) {
            $psi.ArgumentList.Add($a)
        }

        $proc = [System.Diagnostics.Process]::Start($psi)
        $out = $proc.StandardOutput.ReadToEndAsync()
        $err = $proc.StandardError.ReadToEndAsync()
        try { $proc.StandardInput.WriteLine($Password); $proc.StandardInput.Close() } catch { }    # ssh may have quit already
        if (-not $proc.WaitForExit(15000)) { return @{ code = 504; error = 'The Pi took too long to answer the SSH login' } }

        $text = $err.GetAwaiter().GetResult()
        $match = [regex]::Match($out.GetAwaiter().GetResult(), '(?m)^WZKEY:([!-~]{1,100})\r?$')
        if ($proc.ExitCode -eq 0 -and $match.Success) { return @{ key = $match.Groups[1].Value } }
        if ($proc.ExitCode -eq 10) { return @{ code = 502; error = 'Logged in, but the pin manager is not installed. Run "sudo ./install-services.sh" in rpi-networkgpio on the Pi first.' } }
        if ($proc.ExitCode -eq 255) {
            if ($text -match 'IDENTIFICATION HAS CHANGED|Host key verification failed') {
                return @{ code = 409; reason = 'hostkey'; error = 'This address answers with a different SSH host key than before' }
            }
            # not 401, which this module uses for the E-stop key
            if ($text -match 'Permission denied') { return @{ code = 422; error = 'The Pi refused this username and password' } }
            $last = @($text -split "`n" | Where-Object { $_.Trim() })[-1]
            return @{ code = 502; error = "SSH to the Pi failed: $(([string]$last).Trim())" }
        }
        return @{ code = 502; error = 'Logged in, but could not read manager/key. This user needs sudo rights on the Pi.' }
    }
    catch { return @{ code = 500; error = "Could not run ssh: $($_.Exception.Message)" } }
    finally {
        if ($proc) {
            if (-not $proc.HasExited) { try { $proc.Kill($true) } catch { } }
            $proc.Dispose()
        }
        Exit-PodeLockable -Name 'FieldPiLogin'
    }
}
