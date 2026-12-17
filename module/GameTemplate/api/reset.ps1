{
    # Zero every counter (Game2026 equivalent: GET /api/arena/reset).
    # Game2026 also resets and logs the score to ./log/<matchid>.json when the
    # FMS goes PostMatch -> PreMatch; see README.md for where that lives.
    $gameModule = $using:GameModule      # folder name, e.g. GameTemplate or Game2027
    $gameDir    = $using:GameModuleDir   # ./module/<folder>
    . (Join-Path $gameDir 'Game-Common.ps1')
    $cfg = Get-GameConfig -Dir $gameDir
    Lock-PodeObject -Name "$($gameModule)Lock" -ScriptBlock {
        $points = New-GamePoints -Scoring $cfg.Scoring
        Set-PodeState -Name "$($gameModule)Points" -Value $points | Out-Null
        Write-PodeJsonResponse -Depth 6 -Value @{ success = $true; points = $points }
    }
}
