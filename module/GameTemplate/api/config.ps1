{
    # The scorekeeper page builds its buttons from this, so editing
    # config/scoring.json is enough to change the page.
    $gameModule = $using:GameModule      # folder name, e.g. GameTemplate or Game2027
    $gameDir    = $using:GameModuleDir   # ./module/<folder>
    . (Join-Path $gameDir 'Game-Common.ps1')
    $cfg = Get-GameConfig -Dir $gameDir
    Write-PodeJsonResponse -Depth 6 -Value @{ module = $gameModule; scoring = $cfg.Scoring; timing = $cfg.Timing }
}
