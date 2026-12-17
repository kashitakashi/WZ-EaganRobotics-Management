{
    
    if ($webevent.method -eq "post") {
            <# Action to perform if the condition is true #>
        
        Lock-PodeObject -Name "FMSArenaStatusLock" -CheckGlobal -ScriptBlock {
            $Arenastatus = Get-PodeState -Name "FMSArenaStatus" -Value $webevent.data 
        }
        Lock-PodeObject -Name "currentlyplayingLock" -CheckGlobal -ScriptBlock{
            $playerstatus = Get-PodeState -Name "currentlyplaying" 
        }

        if ($playerstatus -ne "CrowdRally") {
            if ($playerAuotmationFlag.automation -eq $true) {
                if (($psobject.data.MatchState -eq 0) -and ($psobject.data.CanStartMatch -eq $true) -and (($playerstatus.Player -ne "Startup") -or ($playerstatus.Player -ne "TeamIntro"))) {
                    if (($playerstatus.Player -eq "Startup") -or ($playerstatus.Player -eq "TeamIntro")) {
                    }
                    else {
                        $playerstatus = Invoke-restmethod -uri "http://$APIAddress/music/change-song" -Method Post -Body @{"Player" = "Startup" } | Out-Null
                        Write-WZLog "Match Ready Switching to Startup music" -Source 'arena'

                    }
                }
                if (($psobject.data.MatchState -ge 1) -and ($psobject.data.MatchState -le 5) -and ($playerstatus.Player -ne "Gameon")) {
                    $playerstatus = Invoke-restmethod -uri "http://$APIAddress/music/change-song" -Method Post -Body @{ "Player" = "Gameon" } | Out-Null
                    Write-WZLog "Match is live switching to Game On and Setting Flag for Match is running" -Source 'arena'
                }
                if (($psobject.data.MatchState -eq 6) -and ($playerstatus.Player -ne "Inbetween" )) {
                    $playerstatus = Invoke-restmethod -uri "http://$APIAddress/music/change-song" -Method Post -Body @{ "Player" = "Inbetween" } | Out-Null
                    Write-WZLog "Match is completed Switching to Inbetween music" -Source 'arena'
                }
            }
        else {
            if (($psobject.data.MatchState -eq 0) -and ($psobject.data.CanStartMatch -eq $true) -and ($ArenaReadyFlag -eq $false)) {
                if (($playerstatus.Player -eq "Startup") -or ($playerstatus.Player -eq "TeamIntro")) {
                }
                else {
                    Write-WZLog "(Automation Disabled) Match is Ready" -Source 'arena'
                    $arenareadyFlag = $true

                }
            }
            if (($psobject.data.MatchState -ge 1) -and ($psobject.data.MatchState -le 5) -and ($gameonFlag -eq $false)) {
                $arenareadyFlag = $false
                $gameonFlag = $true
                Write-WZLog "(Automation Disabled) Match is live" -Source 'arena'
            }
            if (($psobject.data.MatchState -eq 6) -and ($PostgameFlag -eq $false )) {
                Write-WZLog "(Automation Disabled) Match is completed" -Source 'arena'
                $gameonFlag = $false
                $PostgameFlag = $True
            }
        }

    }

    }
}