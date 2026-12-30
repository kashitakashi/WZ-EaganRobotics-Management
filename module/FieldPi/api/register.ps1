{
    # Adds a Pi. The same address again updates its name and key.
    . ./module/FieldPi/FieldPi-Common.ps1
    if (-not (Test-ESRequestKey)) { return }
    $name = ([string]$WebEvent.Data.name).Trim()
    $address = ([string]$WebEvent.Data.host).Trim()
    $key = ([string]$WebEvent.Data.key).Trim()
    $port = 0
    if ($address -notmatch '^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$') { Write-FPError 400 'Address must be an IP address or host name, without http://'; return }
    if (-not [int]::TryParse([string]$WebEvent.Data.port, [ref]$port) -or $port -lt 1 -or $port -gt 65535) { Write-FPError 400 'Port must be 1 to 65535'; return }
    if ($key -notmatch '^[!-~]{1,100}$') { Write-FPError 400 'Enter the key from manager/key on the Pi'; return }
    if (-not $name) { $name = $address }
    if ($name.Length -gt 40) { $name = $name.Substring(0, 40) }

    # only save a Pi that answers with this key
    $new = [pscustomobject]@{ id = [guid]::NewGuid().ToString('N').Substring(0, 8); name = $name; host = $address; port = $port; key = $key }
    $try = Invoke-FPApi -Pi $new -Path '/api/pins'
    if ($try.error) { Write-FPError $try.code $try.error; return }

    Lock-PodeObject -Name 'FieldPiLock' -ScriptBlock {
        $pis = @(Get-FPList)
        $old = $pis | Where-Object { $_.host -eq $address -and [int]$_.port -eq $port } | Select-Object -First 1
        if ($old) { $new.id = $old.id }
        Save-FPList (@($pis | Where-Object { $_.id -ne $new.id }) + $new)
    }
    Write-WZLog "Field Pi '$name' added at $($address):$port" -Source 'fieldpi'
    Write-PodeJsonResponse -Value @{ success = $true; id = $new.id }
}
