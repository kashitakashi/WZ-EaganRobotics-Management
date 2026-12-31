{
        $gametiming = get-content -Path ./module/Game2026/config/gametiming.json | ConvertFrom-Json
        $WSJSONPacket = $WsEvent.Request.body| ConvertFrom-Json
            $serverSettings = Get-Content -Path "./data/server.json"  |ConvertFrom-Json
    #music follows the music module (Modules page), not a server.json flag, and the automation switch
    $musicOn = (@(Get-PodeState -Name 'WZLoadedModules') -contains 'music') -and
        ([string](Get-PodeState -Name 'AutomationStatus').automation -ne 'false')
    #Lights and music run as tasks (Start-WZWork, see ../tasks): anything slow in this file
    #holds up the match clock, because FMS messages are handled one at a time.

        if($WSJSONPacket.type -match "arenastatus"){
            Write-Debug "ArenaStatus Obtained"
            Lock-PodeObject -Name 'FMSArenaStatusLock' -ScriptBlock{
                Set-PodeState -Name 'FMSArenaStatus' -Value $WsEvent.Request.body
            }
            if ($serverSettings.stacklight) { Start-WZWork 'WZStationLights' }
        }elseif ($WSJSONPacket.type -match "matchTiming") {
        Set-PodeState -Name 'FMSArenatimings' -Value $WsEvent.Request.body
       
        }elseif ($WSJSONPacket.type -match "ping") {
        Write-Debug "WSMadepingrequest"
        }elseif ($WSJSONPacket.type -match "matchTime") {
            #gametiming.json is in game time; the FMS clock keeps running through the auto->teleop pause,
            #so take the pause off once teleop starts (the same offset ArenaScoring.ps1 uses)
            $gameSec = $WSJSONPacket.data.MatchTimeSec
            if ($gameSec -ge ($gametiming.autoend + $gametiming.pause)) {$gameSec = $gameSec - $gametiming.pause}
            elseif ($gameSec -ge $gametiming.autoend) {$gameSec = $gametiming.autoend}
            Lock-PodeObject -Name 'FMSArenamatchtime' -ScriptBlock{
                $prevstate = $null
                $prevraw = get-podeState -Name 'FMSArenatimer'
                if ($prevraw -is [string]) {$prevstate = $prevraw | ConvertFrom-Json}
                #save the clock first: scoring reads it, and nothing below may hold it up
                Set-PodeState -Name 'FMSArenatimer' -Value $WsEvent.Request.body

                if($prevstate.data.MatchState -notmatch $WSJSONPacket.data.MatchState){
                    if ($prevstate.data.MatchState -match "3" ) {
                        
                        $currentpoints = Get-PodeState -Name "points"
                        if (($currentpoints.RedAuto) -gt ($currentpoints.blueAuto)) {
                            write-host "red is leading setting leader to red"
                            $Fuelleader ="red"
                            $FuelRunnerup = "blue"
                        }elseif (($currentpoints.RedAuto) -lt ($currentpoints.BlueAuto)) {
                            write-host "Blue is leading setting leader to Blue"
                            $Fuelleader = "blue"
                            $FuelRunnerup = "red"
                        }else{
                            $coinflip = Get-Random -Maximum 2 -Minimum 0 #Maximum is exclusive
                            if ($coinflip -eq 0) {
                                $Fuelleader = "red"
                                $FuelRunnerup = "blue"
                            }
                            if ($coinflip -eq 1) {
                                $Fuelleader = "blue"
                                $FuelRunnerup = "red"
                            }
                            write-host "FMS Desides $Fuelleader Leads"
                        }
                        Set-PodeState -Name "Shifttiming"-Value @{"shift1"=$FuelRunnerup;"shift2"=$Fuelleader;"shift3"=$FuelRunnerup;"shift4"=$Fuelleader;}
                    }

                    
                    if ($WSJSONPacket.data.MatchState -eq "0") {
                        #from post-match, or straight from a running match when the FMS was restarted
                        if ($prevstate.data.MatchState -in 3..6){
                            $arena = get-podestate -name "arenarecorder"
                            if ($arena -is [string]) {$arena = $arena | ConvertFrom-Json}
                            $matchid = if ($null -ne $arena.data.MatchId) {$arena.data.MatchId} else {"unknown"}
                            #locked, so points arriving right now cannot put the old score back
                            Lock-PodeObject -Name "points" -ScriptBlock {
                                $points = Get-PodeState -name "points"
                                $payload = @{ 'R1'=$arena.data.AllianceStations.R1.Team.Id;'R2'=$arena.data.AllianceStations.R2.Team.Id;'R3'=$arena.data.AllianceStations.R3.Team.Id;'B1'=$arena.data.AllianceStations.B1.Team.Id;'B2'=$arena.data.AllianceStations.B2.Team.Id;'B3'=$arena.data.AllianceStations.B3.Team.Id;'Points' = $points;}
                                $resultjson = $payload | convertto-JSON
                                try {
                                    if (!(Test-Path -Path ./log)) {New-Item -ItemType Directory -Path ./log | Out-Null}
                                    #<match>.json is always the newest result; a replayed match keeps the earlier one as <match>_<time>.json
                                    if (Test-Path -Path "./log/$matchid.json") {
                                        $savedat = (Get-Item "./log/$matchid.json").LastWriteTime.ToString('yyyyMMdd-HHmmss-fff')
                                        Move-Item -Path "./log/$matchid.json" -Destination "./log/$($matchid)_$savedat.json" -Force -ErrorAction Stop
                                    }
                                    $resultjson | Out-File -FilePath ./log/$matchid.json -Force -ErrorAction Stop
                                }
                                catch {Write-WZLog "Match $matchid result not saved: $($_.Exception.Message)" -Level Error -Source 'fms' -Detail $resultjson}
                                Set-PodeState -Name 'points' -Value @{ 'RedAuto' = 0;'blueauto' = 0;'Redtele' = 0;'bluetele' = 0;'redend' = 0;'blueend' = 0;'redAutoL1' = 0;'redTeleL1' = 0;'redTeleL2' = 0;'redTeleL3' = 0;'BlueAutoL1' = 0;'BlueTeleL1' = 0;'BlueTeleL2' = 0;'BlueTeleL3' = 0; 'redMinorFoul' = 0;'redMajorFoul' = 0; 'blueMinorFoul'=0;'blueMajorFoul' = 0; "mode"="nonops"} | Out-Null
                            }
                        }
                        $newstate = "PreMatch"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "1") { 
                        
                        $newstate = "StartMatch"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "2") {
                        $newstate = "WarmupPeriod"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "3") {
                        if ($musicOn) {
                            Set-PodeState -Name 'WZMusicWanted' -Value "Gameon" | Out-Null
                            Start-WZWork 'WZMusicChange'
                        }

                        $newstate = "AutoPeriod"
                        Lock-PodeObject -Name "FMSArenaStatusLock" -ScriptBlock {
                            $payload = get-podestate -name "FMSArenaStatus"
                            #kept as the JSON text: as an object it is nested too deep for state.json,
                            #and a saved state.json would then stop the server from starting
                            if ($payload -is [string]) {set-podestate -name "arenarecorder" -value $payload}
                        }
                    }elseif ($WSJSONPacket.data.MatchState -eq  "4") {
                        $newstate = "PausePeriod"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "5") {
                        $newstate = "TeleopPeriod"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "6") {
                        if ($musicOn) {
                            Set-PodeState -Name 'WZMusicWanted' -Value "Inbetween" | Out-Null
                            Start-WZWork 'WZMusicChange'
                        }

                        $newstate = "PostMatch"
                        write-debug "triger Sound end"
                        Send-PodeSignal -Value @{"type"="playaudio";"data"="end.wav"}
                    }elseif ($WSJSONPacket.data.MatchState -eq  "7") {
                        $newstate = "TimeoutActive"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "8") {
                        $newstate = "PostTimeout"
                    }
                    
                    Write-Debug "transtion to $newstate"
                }
            }
            Set-PodeState -name "timerData" -Value $WSJSONPacket.data
            if ($serverSettings.stacklight) { Start-WZWork 'WZHubLights' }
            if (($WSJSONPacket.data.MatchTimeSec -eq 0)-and (($WSJSONPacket.data.MatchState -eq 3) )) {
                write-debug "triger Sound Start"
                        Send-PodeSignal -Value @{"type"="playaudio";"data"="start.wav"}
            }
            if($WSJSONPacket.data.MatchTimeSec -eq ($gametiming.Autoend)){
                write-debug "triger Sound end"
                    Send-PodeSignal -Value @{"type"="playaudio";"data"="end.wav"}
            }
            if($WSJSONPacket.data.MatchTimeSec -eq ($gametiming.Autoend + $gametiming.pause)){
                    write-debug "triger Sound resume"
                    Send-PodeSignal -Value @{"type"="playaudio";"data"="resume.wav"}
            }if($gameSec -eq ($gametiming.transtionshiftend )){
                write-debug "triger Sound powerup-force"
                    Send-PodeSignal -Value @{"type"="playaudio";"data"="powerup-force.wav"}
            }
            if($gameSec -eq ($gametiming.endshift1)){
                write-debug "triger Sound powerup-force"
                    Send-PodeSignal -Value @{"type"="playaudio";"data"="powerup-force.wav"}
            }if($gameSec -eq ($gametiming.endshift2)){
                write-debug "triger Sound powerup-force"
                    Send-PodeSignal -Value @{"type"="playaudio";"data"="powerup-force.wav"}
            }if($gameSec -eq ($gametiming.endshift3 )){
                write-debug "triger Sound powerup-force"
                    Send-PodeSignal -Value @{"type"="playaudio";"data"="powerup-force.wav"}
            }if($gameSec -eq ($gametiming.endshift4)){
                write-debug "triger Sound warning"
                    Send-PodeSignal -Value @{"type"="playaudio";"data"="warning.wav"}
            }
       }
       else {
        write-host $WSJSONPacket.type
       }
       
}