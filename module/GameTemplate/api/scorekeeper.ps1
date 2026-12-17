{
    # Manual scoring by the scorekeeper (Game2026 equivalent: routes/API/scorekeeper.ps1,
    # which had one elseif per button; here the element id comes in the body).
    $gameModule = $using:GameModule      # folder name, e.g. GameTemplate or Game2027
    $gameDir    = $using:GameModuleDir   # ./module/<folder>
    . (Join-Path $gameDir 'Game-Common.ps1')
    $cfg = Get-GameConfig -Dir $gameDir

    Lock-PodeObject -Name "$($gameModule)Lock" -ScriptBlock {
        $points = Get-PodeState -Name "$($gameModule)Points"

        if ($WebEvent.Method -eq 'post') {
            $d = $WebEvent.Data
            $value = if ($null -ne $d.value) { [int]$d.value } else { $null }
            $delta = if ($null -ne $d.delta) { [int]$d.delta } else { $null }
            if ($null -eq $value -and $null -eq $delta) {
                Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = 'Send value or delta' }
                return
            }
            $err = Set-GameCounter -Points $points -Scoring $cfg.Scoring -Alliance ([string]$d.alliance).ToLower() `
                -Element ([string]$d.element) -Value $value -Delta $delta
            if ($err) {
                Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = $err }
                return
            }
            Set-PodeState -Name "$($gameModule)Points" -Value $points | Out-Null
        }

        Write-PodeJsonResponse -Depth 6 -Value @{
            success = $true
            points  = $points
            score   = (Get-GameScore -Points $points -Scoring $cfg.Scoring)
        }
    }
}
