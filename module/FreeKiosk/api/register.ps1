{
    # Add a kiosk, or update one when an existing id is sent.
    # Leave apiKey empty on update to keep the saved key; send clearKey=true to remove it.
    . ./module/FreeKiosk/FreeKiosk-Common.ps1
    $d = $WebEvent.Data

    $name     = ([string]$d.name).Trim()
    $hostName = ([string]$d.host).Trim()
    $location = ([string]$d.location).Trim()
    $apiKey   = [string]$d.apiKey
    $port     = 8080
    if (-not [string]::IsNullOrWhiteSpace([string]$d.port)) {
        if (-not [int]::TryParse([string]$d.port, [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
            Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = 'Port must be 1-65535' }
            return
        }
    }
    if (-not (Test-FKHost $hostName)) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = 'Host must be an IP address or host name (no http:// or port)' }
        return
    }
    if ([string]::IsNullOrWhiteSpace($name)) { $name = $hostName }

    $result = Lock-PodeObject -Name 'FreeKioskLock' -Return -ScriptBlock {
        $kiosks = [System.Collections.Generic.List[object]]::new()
        foreach ($k in Get-FKKiosks) { $kiosks.Add($k) }

        $id = [string]$d.id
        $existing = if ($id) { $kiosks | Where-Object { $_.id -eq $id } | Select-Object -First 1 }
        if ($id -and -not $existing) {
            return @{ code = 404; error = 'Unknown kiosk' }
        }
        $dupe = $kiosks | Where-Object { $_.host -eq $hostName -and [int]$_.port -eq $port -and $_.id -ne $id } | Select-Object -First 1
        if ($dupe) {
            return @{ code = 409; error = "$($hostName):$port is already registered as '$($dupe.name)'" }
        }

        if ($existing) {
            $keep = if ($d.clearKey -eq $true -or [string]$d.clearKey -eq 'true') { '' }
                    elseif ([string]::IsNullOrEmpty($apiKey)) { [string]$existing.apiKey }
                    else { $apiKey }
            $entry = [ordered]@{ id = $existing.id; name = $name; host = $hostName; port = $port; apiKey = $keep; location = $location; added = $existing.added }
            $idx = $kiosks.IndexOf($existing)
            $kiosks[$idx] = [pscustomobject]$entry
        }
        else {
            do { $newId = [guid]::NewGuid().ToString('N').Substring(0, 8) } while ($kiosks | Where-Object { $_.id -eq $newId })
            $entry = [ordered]@{ id = $newId; name = $name; host = $hostName; port = $port; apiKey = $apiKey; location = $location; added = (Get-Date).ToString('s') }
            $kiosks.Add([pscustomobject]$entry)
        }
        Save-FKKiosks -Kiosks $kiosks
        return @{ code = 200; kiosk = [pscustomobject]$entry }
    }

    if ($result.code -ne 200) {
        Write-PodeJsonResponse -StatusCode $result.code -Value @{ success = $false; error = $result.error }
        return
    }

    # Try the kiosk once so the page can say straight away if the address or key is wrong.
    $saved = $result.kiosk
    $probe = Invoke-FKApi -Kiosk $saved -Path '/api/info' -TimeoutSec 3
    Write-PodeJsonResponse -Depth 6 -Value @{
        success = $true
        kiosk   = (ConvertTo-FKPublic $saved)
        online  = $probe.ok
        info    = $probe.data
        error   = $probe.error
    }
}
