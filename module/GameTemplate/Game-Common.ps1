# Shared helpers for the game module. Dot-source this at the top of a route file:
#     . (Join-Path $using:GameModuleDir 'Game-Common.ps1')
# Every function takes what it needs as parameters, so nothing here depends on
# the module's folder name. Copying the folder to module/Game<year> just works.
#
# Game2026 has the same logic written out by hand in each route file
# (ArenaScoring.ps1, score.ps1, scorekeeper.ps1). Here it is driven by
# config/scoring.json and config/gametiming.json instead, so a new season
# mostly means editing those two files.

function Get-GameConfig {
    param([Parameter(Mandatory)][string]$Dir)
    @{
        Timing  = Get-Content -Path (Join-Path $Dir 'config/gametiming.json') -Raw | ConvertFrom-Json
        Scoring = Get-Content -Path (Join-Path $Dir 'config/scoring.json') -Raw | ConvertFrom-Json
    }
}

# A fresh, all-zero score table for both alliances.
function New-GamePoints {
    param([Parameter(Mandatory)]$Scoring)
    $points = @{ mode = 'nonops' }
    foreach ($alliance in 'red', 'blue') {
        $elements = @{}
        foreach ($el in $Scoring.elements) { $elements[$el.id] = 0 }
        $points[$alliance] = @{
            elements = $elements
            fouls    = @{ minor = 0; major = 0 }
            sensor   = @{ auto = 0; tele = 0; end = 0 }
        }
    }
    $points
}

# Works out which part of the match we are in.
# FMS MatchState: 0 PreMatch, 1 StartMatch, 2 Warmup, 3 Auto, 4 Pause, 5 Teleop,
#                 6 PostMatch, 7 TimeoutActive, 8 PostTimeout
# gametiming.json is in GAME time. The FMS MatchTimeSec keeps counting through
# the auto->teleop pause, so the pause is taken off once teleop has started.
function Get-GamePeriod {
    param([Parameter(Mandatory)]$Timing, $TimerData, [bool]$TestMode = $false)
    $state  = if ($null -ne $TimerData) { [int]$TimerData.MatchState } else { -1 }
    $rawSec = if ($null -ne $TimerData) { [double]$TimerData.MatchTimeSec } else { 0 }

    $gameSec = $rawSec
    if ($gameSec -ge ($Timing.autoend + $Timing.pause)) { $gameSec -= $Timing.pause }
    elseif ($gameSec -ge $Timing.autoend) { $gameSec = $Timing.autoend }

    # CHANGE ME: add game specific periods (Game2026 had shift1..shift4 here).
    $period = switch ($state) {
        3 { 'auto' }
        4 { 'pause' }
        5 { if ($gameSec -ge $Timing.endgamestart) { 'end' } else { 'tele' } }
        default { 'nonops' }
    }
    # Test mode comes from Pode (ArenaOverride.TestMode via /api/arena/test), not the FMS.
    if ($period -eq 'nonops' -and $TestMode) { $period = 'test' }

    @{ period = $period; gameSec = $gameSec; matchTimeSec = $rawSec; matchState = $state }
}

# Totals for both alliances, with a per-element breakdown for score displays.
function Get-GameScore {
    param([Parameter(Mandatory)]$Points, [Parameter(Mandatory)]$Scoring)
    $result = @{ mode = $Points.mode }
    foreach ($alliance in 'red', 'blue') {
        $opponent = if ($alliance -eq 'red') { 'blue' } else { 'red' }
        $own = $Points[$alliance]
        $breakdown = [ordered]@{}
        $total = 0
        foreach ($el in $Scoring.elements) {
            $count = [int]$own.elements[$el.id]
            $value = $count * [int]$el.points
            $breakdown[$el.id] = @{ count = $count; points = $value }
            $total += $value
        }
        $sensor = [int]$own.sensor.auto + [int]$own.sensor.tele + [int]$own.sensor.end
        # Fouls committed by the OPPONENT score for this alliance.
        $foulPoints = ([int]$Points[$opponent].fouls.minor * [int]$Scoring.fouls.minor.points) +
                      ([int]$Points[$opponent].fouls.major * [int]$Scoring.fouls.major.points)
        $total += $sensor + $foulPoints
        $result[$alliance] = @{
            total      = $total
            elements   = $breakdown
            sensor     = @{ auto = $own.sensor.auto; tele = $own.sensor.tele; end = $own.sensor.end; total = $sensor }
            fouls      = @{ minor = $own.fouls.minor; major = $own.fouls.major }
            foulPoints = $foulPoints
        }
    }
    $result
}

# Set one counter for one alliance. $Element is an element id from scoring.json,
# or 'minorFoul' / 'majorFoul' (fouls committed BY this alliance).
# Returns $null on success, or an error message.
function Set-GameCounter {
    param(
        [Parameter(Mandatory)]$Points, [Parameter(Mandatory)]$Scoring,
        [Parameter(Mandatory)][string]$Alliance, [Parameter(Mandatory)][string]$Element,
        [Nullable[int]]$Value, [Nullable[int]]$Delta
    )
    if ($Alliance -notin 'red', 'blue') { return "Unknown alliance '$Alliance'" }
    $side = $Points[$Alliance]

    if ($Element -in 'minorFoul', 'majorFoul') {
        $key = $Element -replace 'Foul$', ''
        $new = if ($null -ne $Value) { $Value } else { [int]$side.fouls[$key] + [int]$Delta }
        $side.fouls[$key] = [Math]::Max(0, $new)
        return $null
    }

    $el = $Scoring.elements | Where-Object id -eq $Element | Select-Object -First 1
    if (-not $el) { return "Unknown element '$Element'" }
    $new = if ($null -ne $Value) { $Value } else { [int]$side.elements[$Element] + [int]$Delta }
    $new = [Math]::Max(0, $new)
    if ($null -ne $el.max) { $new = [Math]::Min($new, [int]$el.max) }
    $side.elements[$Element] = $new

    # Group cap: elements in the same group share one limit (Game2026 did this by
    # hand for tower levels L1-L3: three robots, one level each). Take the
    # overflow off the OTHER members of the group so the newest entry wins.
    if ($el.group -and $Scoring.groups.($el.group)) {
        $groupMax = [int]$Scoring.groups.($el.group).max
        $members = @($Scoring.elements | Where-Object { $_.group -eq $el.group -and $_.id -ne $Element })
        $used = $new + ($members | ForEach-Object { [int]$side.elements[$_.id] } | Measure-Object -Sum).Sum
        foreach ($m in $members) {
            if ($used -le $groupMax) { break }
            $take = [Math]::Min([int]$side.elements[$m.id], $used - $groupMax)
            $side.elements[$m.id] -= $take
            $used -= $take
        }
    }
    return $null
}
