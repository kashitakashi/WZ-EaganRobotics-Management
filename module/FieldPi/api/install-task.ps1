{
    # Pode task, started by register.ps1. Installs the Pi services, then adds the Pi to the list.
    # Progress is in the FieldPiInstall state, which the page reads from /api/fieldpi/install.
    param($Name, $Address, $Port, $User, $Password)
    . ./module/FieldPi/FieldPi-Common.ps1
    . ./module/FieldPi/FieldPi-Ssh.ps1
    . ./module/FieldPi/FieldPi-Package.ps1
    try {
        $res = Install-FPServices -Address $Address -User $User -Password $Password
        if (-not $res.error) {
            $added = Add-FPPi -Name $Name -Address $Address -Port $Port -Key $res.key -Tries 15
            if ($added.error) { $res = @{ error = "Installed, but $($added.error)"; note = $res.note } }
        }
    }
    catch { $res = @{ error = "The install stopped: $($_.Exception.Message)" } }
    if ($res.note) { Write-WZLog $res.note -Level Warning -Source 'fieldpi' }
    if ($res.error) {
        Write-WZLog "Install on field Pi $Address failed: $($res.error)" -Level Error -Source 'fieldpi' -Detail ([string]$res.detail)
        Set-FPInstall @{ state = 'failed'; host = $Address; message = $res.error; detail = [string]$res.detail; note = [string]$res.note }
    }
    else {
        Write-WZLog "Installed rpi-networkgpio $($res.version) on field Pi $Address" -Source 'fieldpi'
        Set-FPInstall @{ state = 'ok'; host = $Address; message = 'Installed and running'; id = $added.id; version = $res.version; note = [string]$res.note }
    }
}
