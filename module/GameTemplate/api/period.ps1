{
    # Which part of the match we are in (Game2026 equivalent: the /api/arena/Shifttiming route).
    # "timerData" is written by the FMS websocket handler on every matchTime message.
    $gameModule = $using:GameModule      # folder name, e.g. GameTemplate or Game2027
    $gameDir    = $using:GameModuleDir   # ./module/<folder>
    . (Join-Path $gameDir 'Game-Common.ps1')
    $cfg = Get-GameConfig -Dir $gameDir
    $override = Get-PodeState -Name 'ArenaOverride'
    $info = Get-GamePeriod -Timing $cfg.Timing -TimerData (Get-PodeState -Name 'timerData') -TestMode ([bool]$override.TestMode)
    Write-PodeJsonResponse -Value $info
}
