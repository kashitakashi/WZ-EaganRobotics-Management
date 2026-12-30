{
    # Adds a Pi. The same address again updates its name and key.
    # Takes the manager key, or an SSH login that this server uses once to read the key.
    # If the Pi services are missing it starts installing them and answers with installing = true.
    . ./module/FieldPi/FieldPi-Common.ps1
    if (-not (Test-ESRequestKey)) { return }
    $name = ([string]$WebEvent.Data.name).Trim()
    $address = ([string]$WebEvent.Data.host).Trim()
    $key = ([string]$WebEvent.Data.key).Trim()
    $port = 0
    if ($address -notmatch '^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$') { Write-FPError 400 'Address must be an IP address or host name, without http://'; return }
    if (-not [int]::TryParse([string]$WebEvent.Data.port, [ref]$port) -or $port -lt 1 -or $port -gt 65535) { Write-FPError 400 'Port must be 1 to 65535'; return }
    if (-not $name) { $name = $address }
    if ($name.Length -gt 40) { $name = $name.Substring(0, 40) }
    $tries = 1
    if (-not $key -and $WebEvent.Data.user) {
        $user = ([string]$WebEvent.Data.user).Trim()
        $password = [string]$WebEvent.Data.password
        if ($user -notmatch '^[A-Za-z_][A-Za-z0-9_.-]{0,31}$') { Write-FPError 400 'That is not a valid username'; return }
        if ($password -notmatch '^[^\x00-\x1f]{1,200}$') { Write-FPError 400 'Enter the password'; return }
        . ./module/FieldPi/FieldPi-Ssh.ps1
        $login = Get-FPKeyOverSsh -Address $address -User $user -Password $password -NewHostKey ($WebEvent.Data.newHostKey -eq $true)
        if ($login.error) { Write-FPError $login.code $login.error ([string]$login.reason); return }
        if ($login.install) {
            if ($login.old -and $WebEvent.Data.replace -ne $true) {
                Write-FPError 409 "This Pi already runs $($login.old -join ', ') from another folder" 'replace'
                return
            }
            if (-not (Test-FPMatchAllows)) { return }
            $busy = Lock-PodeObject -Name 'FieldPiLock' -Return -ScriptBlock {
                if ((Get-FPInstall).state -eq 'running') { return $true }
                Set-FPInstall @{ state = 'running'; host = $address; message = 'Installing' }
                return $false
            }
            if ($busy) { Write-FPError 409 'Another Pi is being installed right now. Wait until that is done.' 'installing'; return }
            Write-WZLog "Installing the services on field Pi $address" -Source 'fieldpi'
            $null = Invoke-PodeTask -Name 'FieldPiInstall' -ArgumentList @{ Name = $name; Address = $address; Port = $port; User = $user; Password = $password }
            Write-PodeJsonResponse -StatusCode 202 -Value @{ success = $true; installing = $true }
            return
        }
        $key = $login.key
        if ($login.started) { $tries = 6 }    # the manager was off and needs a moment
    }
    if ($key -notmatch '^[!-~]{1,100}$') { Write-FPError 400 'Enter the key from manager/key on the Pi'; return }
    $added = Add-FPPi -Name $name -Address $address -Port $port -Key $key -Tries $tries
    if ($added.error) { Write-FPError $added.code $added.error; return }
    Write-PodeJsonResponse -Value @{ success = $true; id = $added.id }
}
