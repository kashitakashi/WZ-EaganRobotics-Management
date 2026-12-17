{
    # Totals for score displays (Game2026 equivalent: routes/API/score.ps1).
    $gameModule = $using:GameModule      # folder name, e.g. GameTemplate or Game2027
    $gameDir    = $using:GameModuleDir   # ./module/<folder>
    . (Join-Path $gameDir 'Game-Common.ps1')
    $cfg = Get-GameConfig -Dir $gameDir
    Lock-PodeObject -Name "$($gameModule)Lock" -ScriptBlock {
        $points = Get-PodeState -Name "$($gameModule)Points"
        Write-PodeJsonResponse -Depth 6 -Value (Get-GameScore -Points $points -Scoring $cfg.Scoring)
    }
}
