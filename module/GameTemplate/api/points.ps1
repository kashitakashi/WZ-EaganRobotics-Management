{
    # Counted points from a field sensor or script, e.g. POST /api/game/points/red/1
    # (Game2026 equivalent: routes/API/ArenaScoring.ps1).
    # Points land in the bucket for the current period. Outside a match nothing
    # is counted, except in test mode, which counts as teleop.
    $gameModule = $using:GameModule      # folder name, e.g. GameTemplate or Game2027
    $gameDir    = $using:GameModuleDir   # ./module/<folder>
    . (Join-Path $gameDir 'Game-Common.ps1')
    $cfg = Get-GameConfig -Dir $gameDir
    $alliance = ([string]$WebEvent.Parameters['alliance']).ToLower()
    $score = 0
    if ($alliance -notin 'red', 'blue' -or -not [int]::TryParse([string]$WebEvent.Parameters['score'], [ref]$score)) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = 'Use /api/game/points/<red|blue>/<whole number>' }
        return
    }
    if (-not $cfg.Scoring.sensor.enabled) {
        Write-PodeJsonResponse -StatusCode 404 -Value @{ success = $false; error = 'Counted points are turned off in scoring.json' }
        return
    }

    $override = Get-PodeState -Name 'ArenaOverride'
    $info = Get-GamePeriod -Timing $cfg.Timing -TimerData (Get-PodeState -Name 'timerData') -TestMode ([bool]$override.TestMode)
    $bucket = switch ($info.period) { 'auto' { 'auto' } 'tele' { 'tele' } 'end' { 'end' } 'test' { 'tele' } default { $null } }

    # CHANGE ME: game specific "does this count right now" rules go here.
    # Game2026 example: in teleop a hub only scored during its alliance's shift
    # (Shifttiming state), so fuel outside the active shift was dropped.

    Lock-PodeObject -Name "$($gameModule)Lock" -ScriptBlock {
        $points = Get-PodeState -Name "$($gameModule)Points"
        if ($bucket) {
            $points[$alliance].sensor[$bucket] += $score
            $points.mode = $info.period
            Set-PodeState -Name "$($gameModule)Points" -Value $points | Out-Null
        }
        Write-PodeJsonResponse -Depth 6 -Value @{
            success = $true
            counted = [bool]$bucket
            period  = $info.period
            sensor  = $points[$alliance].sensor
        }
    }
}
