# FieldPi module helpers. Route files dot-source this file.
# Talks to manager/main.py from the rpi-networkgpio repo, which runs on each Pi.
# Changes need the E-stop key, because moving a pin can disconnect a stop button.
. ./module/EStop/EStop-Common.ps1

$FPFile = './data/fieldpis.json'

function Get-FPList {
    if (-not (Test-Path $FPFile)) { return @() }
    return @((Get-Content $FPFile -Raw | ConvertFrom-Json -ErrorAction Stop).pis | Where-Object { $_ })
}

function Save-FPList {
    param([object[]]$Pis)
    $tmp = "$FPFile.tmp"
    @{ pis = @($Pis) } | ConvertTo-Json -Depth 4 | Set-Content -Path $tmp -ErrorAction Stop
    if (-not $IsWindows) { chmod 600 $tmp }
    Move-Item -Path $tmp -Destination $FPFile -Force -ErrorAction Stop
}

function Write-FPError {
    param([int]$Code, [string]$Message, [string]$Reason = '')
    Write-PodeJsonResponse -StatusCode $Code -Value @{ success = $false; error = $Message; reason = $Reason }
}

# The Pi named in the URL. Answers 404 and returns nothing when there is none.
function Get-FPFromRequest {
    $id = [string]$WebEvent.Parameters['id']
    $found = Get-FPList | Where-Object { $_.id -ceq $id } | Select-Object -First 1
    if (-not $found) { Write-FPError 404 'Unknown Pi' }
    return $found
}

# Calls a Pi. Returns @{ code; data; error } and never throws.
function Invoke-FPApi {
    param($Pi, [string]$Path, $Body)
    # no waiting here: a waiting request holds a thread too. The page tries again by itself.
    try { Enter-PodeLockable -Name 'FieldPiCall' -Timeout 0 }
    catch { return @{ code = 503; error = 'Busy talking to a Pi, try again' } }
    try {
        $params = @{
            Uri = "http://$($Pi.host):$($Pi.port)$Path"; Headers = @{ 'X-Manager-Key' = [string]$Pi.key }
            TimeoutSec = 3; SkipHttpErrorCheck = $true; NoProxy = $true; MaximumRedirection = 0; ErrorAction = 'Stop'
        }
        if ($null -ne $Body) {
            $params.Method = 'Post'
            $params.ContentType = 'application/json'
            $params.Body = $Body | ConvertTo-Json -Depth 6 -Compress
        }
        $resp = Invoke-WebRequest @params
        $data = $resp.Content | ConvertFrom-Json -ErrorAction Stop
        $code = [int]$resp.StatusCode
        if ($code -eq 401) { return @{ code = 502; error = 'The Pi refused its manager key. Add it again with the key from manager/key.' } }
        if ($code -ge 300 -or -not $data.success) { return @{ code = $(if ($code -ge 400) { $code } else { 502 }); error = [string]$data.error } }
        return @{ code = $code; data = $data; error = '' }
    }
    catch { return @{ code = 502; error = "The Pi did not answer: $($_.Exception.Message)" } }
    finally { Exit-PodeLockable -Name 'FieldPiCall' }
}

# Saves a Pi, but only if it answers with this key. The same address again updates its name and key.
# Returns @{ id } or @{ code; error }.
function Add-FPPi {
    param([string]$Name, [string]$Address, [int]$Port, [string]$Key, [int]$Tries = 1)
    $new = [pscustomobject]@{ id = [guid]::NewGuid().ToString('N').Substring(0, 8); name = $Name; host = $Address; port = $Port; key = $Key }
    $try = Invoke-FPApi -Pi $new -Path '/api/pins'
    while ($try.error -and --$Tries -gt 0) {
        Start-Sleep -Seconds 1
        $try = Invoke-FPApi -Pi $new -Path '/api/pins'
    }
    if ($try.error) { return @{ code = $try.code; error = $try.error } }
    Lock-PodeObject -Name 'FieldPiLock' -ScriptBlock {
        $pis = @(Get-FPList)
        $old = $pis | Where-Object { $_.host -eq $new.host -and [int]$_.port -eq $new.port } | Select-Object -First 1
        if ($old) { $new.id = $old.id }
        Save-FPList (@($pis | Where-Object { $_.id -ne $new.id }) + $new)
    }
    Write-WZLog "Field Pi '$Name' added at $($Address):$Port" -Source 'fieldpi'
    return @{ id = $new.id }
}

# The newest install, see api/install-task.ps1. Cleared when the server starts.
function Get-FPInstall {
    $install = Get-PodeState -Name 'FieldPiInstall'
    if ($install) { return $install }
    return @{ state = 'none' }
}
function Set-FPInstall {
    param([hashtable]$Value)
    $null = Set-PodeState -Name 'FieldPiInstall' -Value $Value
}

# Changes restart services on the Pi, and a restarting button service counts as pressed.
# Match state 0 (before a match) is the same number in Lite v1 and v2.
function Test-FPMatchAllows {
    if ($WebEvent.Data.force -eq $true) { return $true }
    $raw = Get-PodeState -Name 'FMSArenatimer'
    if ($raw -isnot [string]) { return $true }    # not connected to the FMS
    try { $state = ($raw | ConvertFrom-Json).data.MatchState } catch { return $true }
    if ($null -eq $state -or [int]$state -eq 0) { return $true }
    Write-FPError 409 'A match is running or has not been cleared yet' 'match'
    return $false
}
