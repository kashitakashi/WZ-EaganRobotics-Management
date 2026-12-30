# EStop module helpers.
# Route files run in Pode runspaces that do not see functions from routes.ps1,
# so each route file dot-sources this file:  . ./module/EStop/EStop-Common.ps1

$ESStations  = @('R1', 'R2', 'R3', 'B1', 'B2', 'B3')
$ESKeyFile   = './data/estop.json'         # { "key": "..." }, gitignored like all of data/
$ESStateFile = './data/estop-state.json'
$ESDeviceFile = './data/estop-devices.json' # the button Pis we expect to hear from
$ESPlcStaleMs = 2000                       # software PLC counts as offline after this
$ESDeviceStaleMs = 2000                    # a button Pi's stops count as pressed after this

function New-ESState {
    param([bool]$FieldPressed = $false)
    $stations = @{}
    foreach ($s in $ESStations) { $stations[$s] = @{ estop = $false; astop = $false } }
    return @{ field = $FieldPressed; stations = $stations; changed = $null }
}

# The saved state. A missing file is a first run (nothing pressed). A file that cannot be
# read could be hiding a stop, so that starts with the field E-stop pressed.
function Read-ESState {
    if (-not (Test-Path $ESStateFile)) { return New-ESState }
    try {
        $saved = Get-Content $ESStateFile -Raw | ConvertFrom-Json -ErrorAction Stop
        $state = New-ESState
        if ($saved.field -isnot [bool]) { throw 'field is missing' }
        $state.field = $saved.field
        $state.changed = $saved.changed
        foreach ($s in $ESStations) {
            foreach ($t in @('estop', 'astop')) {
                if ($saved.stations.$s.$t -isnot [bool]) { throw "$s $t is missing" }
                $state.stations[$s][$t] = $saved.stations.$s.$t
            }
        }
        return $state
    }
    catch {
        Write-WZLog "data/estop-state.json could not be read, starting with the field E-stop pressed: $_" -Level Error -Source 'estop'
        return New-ESState -FieldPressed $true
    }
}

# Written to a temporary file first, so a crash cannot leave half a file.
function Save-ESState {
    param($State)
    $tmp = "$ESStateFile.tmp"
    $State | ConvertTo-Json -Depth 5 | Set-Content -Path $tmp -ErrorAction Stop
    Move-Item -Path $tmp -Destination $ESStateFile -Force -ErrorAction Stop
}

# Makes a random key on the first run.
function Initialize-ESKey {
    if (Get-ESKey) { return }
    $bytes = [System.Security.Cryptography.RandomNumberGenerator]::GetBytes(12)
    @{ key = [Convert]::ToHexString($bytes).ToLower() } | ConvertTo-Json | Set-Content -Path $ESKeyFile
    if (-not $IsWindows) { chmod 600 $ESKeyFile }
    Write-WZLog "Made a new E-stop key, see $ESKeyFile" -Source 'estop'
}

function Get-ESKey {
    if (-not (Test-Path $ESKeyFile)) { return '' }
    try { return [string](Get-Content $ESKeyFile -Raw | ConvertFrom-Json -ErrorAction Stop).key }
    catch { return '' }
}

# Checks the X-EStop-Key header. Answers 401 and returns $false when it is wrong.
function Test-ESRequestKey {
    $key = Get-ESKey
    $sent = [string](Get-PodeHeader -Name 'X-EStop-Key')
    $ok = $key -and [System.Security.Cryptography.CryptographicOperations]::FixedTimeEquals(
        [Text.Encoding]::UTF8.GetBytes($key), [Text.Encoding]::UTF8.GetBytes($sent))
    if (-not $ok) { Write-PodeJsonResponse -StatusCode 401 -Value @{ success = $false; error = 'Wrong or missing E-stop key' } }
    return [bool]$ok
}

function Get-ESNow { return [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }

# ---- Button Pis (pi/estop_buttons.py) ----------------------------------------------------
# Kept apart from the state above: a physical button is pressed for as long as it is pushed in,
# and the page cannot clear it. EStopDevices is
#   @{ name = @{ seen; offline; buttons = @( @{ target; type; pressed } ) } }
# Call these functions inside the EStopLock.

# The Pis we expect, from the last run. They get the usual time to check in, and after that
# their buttons count as pressed.
function Read-ESDevices {
    $devices = @{}
    if (-not (Test-Path $ESDeviceFile)) { return $devices }
    try {
        $saved = Get-Content $ESDeviceFile -Raw | ConvertFrom-Json -ErrorAction Stop
        foreach ($p in $saved.PSObject.Properties) {
            $devices[$p.Name] = @{
                seen = Get-ESNow; offline = $false
                buttons = @($p.Value | ForEach-Object { @{ target = [string]$_.target; type = [string]$_.type; pressed = $false } })
            }
        }
    }
    catch { Write-WZLog "data/estop-devices.json could not be read, button Pis are unknown until they report: $_" -Level Error -Source 'estop' }
    return $devices
}

function Save-ESDevices {
    param($Devices)
    $out = [ordered]@{}
    foreach ($n in ($Devices.Keys | Sort-Object)) {
        $out[$n] = @($Devices[$n].buttons | ForEach-Object { [ordered]@{ target = $_.target; type = $_.type } })
    }
    $tmp = "$ESDeviceFile.tmp"
    ConvertTo-Json -InputObject $out -Depth 5 | Set-Content -Path $tmp -ErrorAction Stop
    Move-Item -Path $tmp -Destination $ESDeviceFile -Force -ErrorAction Stop
}

# Marks each Pi online or offline and logs the change.
function Update-ESDevices {
    param($Devices)
    $now = Get-ESNow
    foreach ($n in @($Devices.Keys)) {
        $off = ($now - [long]$Devices[$n].seen) -ge $ESDeviceStaleMs
        if ($off -eq $Devices[$n].offline) { continue }
        $Devices[$n].offline = $off
        if ($off) { Write-WZLog "Button Pi '$n' went silent, its stops count as pressed" -Level Error -Source 'estop' }
        else { Write-WZLog "Button Pi '$n' is back" -Source 'estop' }
    }
}

# What Lite and the displays get: a stop is on if it was pressed on the page or through the
# API, or if a physical button is in, or if that button's Pi is silent.
function Get-ESEffective {
    param($State, $Devices)
    $out = New-ESState -FieldPressed $State.field
    foreach ($s in $ESStations) { foreach ($t in @('estop', 'astop')) { $out.stations[$s][$t] = $State.stations[$s][$t] } }
    foreach ($d in $Devices.Values) {
        foreach ($b in $d.buttons) {
            if (-not ($b.pressed -or $d.offline)) { continue }
            if ($b.target -eq 'field') { $out.field = $true } else { $out.stations[$b.target][$b.type] = $true }
        }
    }
    return $out
}

# What GET /api/arena/estop returns.
function Get-ESPublic {
    param($State, $Plc, $Devices)
    Update-ESDevices $Devices
    $effective = Get-ESEffective $State $Devices
    $online = ((Get-ESNow) - [long]$Plc.seen) -lt $ESPlcStaleMs
    $lite = $online -and [bool]$Plc.lite
    $c = @($Plc.coils)
    $lights = $null
    # Coil order from cheesy-arena-lite v2 plc/plc.go
    if ($lite -and $c.Count -ge 9) {
        $lights = [ordered]@{
            matchReset = $c[1]; green = $c[2]; orange = $c[3]; red = $c[4]; blue = $c[5]
            buzzer = $c[6]; fieldReset = $c[7]; awardsMode = $c[8]
        }
    }
    return [ordered]@{
        success  = $true
        field    = $effective.field
        stations = $effective.stations
        changed  = $State.changed
        # the part of the above that "clear" can turn off
        clearable = [ordered]@{ field = $State.field; stations = $State.stations }
        devices  = @($Devices.Keys | Sort-Object | ForEach-Object {
            [ordered]@{ name = $_; online = -not $Devices[$_].offline; buttons = @($Devices[$_].buttons) }
        })
        plc      = [ordered]@{ online = $online; liteConnected = $lite; coils = $lights }
    }
}
