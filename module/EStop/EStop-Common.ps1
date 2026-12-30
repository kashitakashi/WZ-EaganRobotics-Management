# EStop module helpers.
# Route files run in Pode runspaces that do not see functions from routes.ps1,
# so each route file dot-sources this file:  . ./module/EStop/EStop-Common.ps1

$ESStations  = @('R1', 'R2', 'R3', 'B1', 'B2', 'B3')
$ESKeyFile   = './data/estop.json'         # { "key": "..." }, gitignored like all of data/
$ESStateFile = './data/estop-state.json'
$ESPlcStaleMs = 2000                       # software PLC counts as offline after this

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

# What GET /api/arena/estop returns.
function Get-ESPublic {
    param($State, $Plc)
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
        field    = $State.field
        stations = $State.stations
        changed  = $State.changed
        plc      = [ordered]@{ online = $online; liteConnected = $lite; coils = $lights }
    }
}
