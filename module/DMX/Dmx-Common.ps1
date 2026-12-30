# DMX module helpers.
# Route files run in Pode runspaces that do not see functions from routes.ps1,
# so each route file dot-sources this file:  . ./module/DMX/Dmx-Common.ps1
#
# ./data/dmx.json (gitignored) holds:
#   settings  enabled, protocol (artnet|sacn), address, startUniverse, priority, startScene, cid
#   fixtures  id, name, output (1-8), address (1-512), channels (names, in DMX order)
#   scenes    id, name, fade (seconds), levels { fixtureId: [0-255, ...] }

# Channels that make light: master and blackout act on these. A fixture with a dimmer is
# dimmed by its dimmer alone, so its colors keep their mix.
$DmxColors = @('red', 'green', 'blue', 'white', 'warm white', 'cool white', 'amber', 'uv', 'lime', 'cyan', 'magenta', 'yellow')

function Get-DmxConfig {
    $config = $null
    if (Test-Path './data/dmx.json') {
        # A broken file must stop here: saving over it would lose every fixture and scene.
        try { $config = Get-Content './data/dmx.json' -Raw | ConvertFrom-Json -ErrorAction Stop }
        catch { throw "data/dmx.json could not be read: $($_.Exception.Message)" }
    }
    $s = $config.settings
    $protocol = if ($s.protocol -eq 'sacn') { 'sacn' } else { 'artnet' }
    return [pscustomobject]@{
        settings = [pscustomobject]@{
            enabled       = [bool]$s.enabled
            protocol      = $protocol
            address       = [string]$s.address
            startUniverse = if ($null -ne $s.startUniverse) { [int]$s.startUniverse } elseif ($protocol -eq 'sacn') { 1 } else { 0 }
            priority      = if ($null -ne $s.priority) { [int]$s.priority } else { 100 }
            startScene    = [string]$s.startScene
            cid           = if ($s.cid) { [string]$s.cid } else { [guid]::NewGuid().ToString() }
        }
        fixtures = @($config.fixtures | Where-Object { $_ })
        scenes   = @($config.scenes | Where-Object { $_ })
    }
}

# Writes a new file and swaps it in, so a power cut never leaves half a file.
function Save-DmxConfig {
    param([Parameter(Mandatory)] $Config)
    $Config | ConvertTo-Json -Depth 8 | Set-Content -Path './data/dmx.json.new' -Encoding utf8 -ErrorAction Stop
    Move-Item -Path './data/dmx.json.new' -Destination './data/dmx.json' -Force -ErrorAction Stop
}

# Gives the engine the settings and the list of used channels.
function Set-DmxEngine {
    param([Parameter(Mandatory)] $Config)
    $patched = [System.Collections.Generic.List[int]]::new()
    $light = [System.Collections.Generic.List[int]]::new()
    foreach ($f in $Config.fixtures) {
        $channels = @($f.channels)
        $first = ([int]$f.output - 1) * 512 + [int]$f.address - 1
        $hasDimmer = $channels -contains 'dimmer'
        for ($i = 0; $i -lt $channels.Count; $i++) {
            $patched.Add($first + $i)
            if ($channels[$i] -eq 'dimmer' -or (-not $hasDimmer -and $DmxColors -contains $channels[$i])) { $light.Add($first + $i) }
        }
    }
    [WzDmxEngine]::SetPatch($patched.ToArray(), $light.ToArray())
    $s = $Config.settings
    [WzDmxEngine]::Configure($s.enabled, $s.protocol, $s.address, $s.startUniverse, $s.priority, $s.cid)
}

function Get-DmxFixtureLevels {
    param([Parameter(Mandatory)] $Fixture)
    return [int[]][WzDmxEngine]::GetLevels([int]$Fixture.output - 1, [int]$Fixture.address - 1, @($Fixture.channels).Count)
}

function Set-DmxFixtureLevels {
    param([Parameter(Mandatory)] $Fixture, [Parameter(Mandatory)] [byte[]]$Levels, [int]$FadeMs = 0)
    [WzDmxEngine]::SetLevels([int]$Fixture.output - 1, [int]$Fixture.address - 1, $Levels, $FadeMs)
}

# Fixtures added after a scene was saved are not in it, and are left as they are.
function Invoke-DmxScene {
    param([Parameter(Mandatory)] $Config, [Parameter(Mandatory)] $Scene, [int]$FadeMs)
    foreach ($f in $Config.fixtures) {
        $levels = $Scene.levels.($f.id)
        if ($null -ne $levels) { Set-DmxFixtureLevels -Fixture $f -Levels ([byte[]]@($levels)) -FadeMs $FadeMs }
    }
}

function New-DmxId { return [guid]::NewGuid().ToString('N').Substring(0, 8) }

# Whole number in a range, or an error the page can show.
function Get-DmxNumber {
    param($Value, [int]$Min, [int]$Max, [string]$Name)
    $n = 0
    if (-not [int]::TryParse([string]$Value, [ref]$n) -or $n -lt $Min -or $n -gt $Max) {
        throw "$Name must be a whole number from $Min to $Max"
    }
    return $n
}

# Fade time in seconds (0-60, decimals allowed) as milliseconds.
function Get-DmxFadeMs {
    param($Value)
    if ($null -eq $Value -or [string]$Value -eq '') { return 0 }
    $n = 0.0
    $style = [System.Globalization.NumberStyles]::Float
    $text = [System.Convert]::ToString($Value, [cultureinfo]::InvariantCulture)
    if (-not [double]::TryParse($text, $style, [cultureinfo]::InvariantCulture, [ref]$n) -or -not ($n -ge 0 -and $n -le 60)) {
        throw 'Fade must be from 0 to 60 seconds'
    }
    return [int]($n * 1000)
}

function Get-DmxName {
    param($Value, [string]$What)
    $name = ([string]$Value).Trim()
    if (-not $name -or $name.Length -gt 60) { throw "$What needs a name of up to 60 characters" }
    return $name
}

# Runs one change to dmx.json. The script block gets the config and returns the answer.
# Anything it throws goes back to the page as the error, and nothing is saved.
function Invoke-DmxChange {
    param([Parameter(Mandatory)] [scriptblock]$Change, [switch]$NoSave)
    try {
        $answer = Lock-PodeObject -Name 'DmxLock' -Return -ScriptBlock {
            # caught in here, because Lock-PodeObject would log a refused form as a server error
            try {
                $config = Get-DmxConfig
                $r = & $Change $config
                if (-not $NoSave) {
                    Save-DmxConfig -Config $config
                    Set-DmxEngine -Config $config
                }
                return $r
            }
            catch { return @{ refused = $_.Exception.Message } }
        }
        if ($answer -is [hashtable] -and $answer.refused) { throw $answer.refused }
        $value = @{ success = $true }
        if ($answer -is [hashtable]) { foreach ($k in $answer.Keys) { $value[$k] = $answer[$k] } }
        Write-PodeJsonResponse -Value $value -Depth 8
    }
    catch {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = $_.Exception.Message }
    }
}
