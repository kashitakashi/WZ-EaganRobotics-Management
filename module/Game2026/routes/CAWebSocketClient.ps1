{
        $gametiming = get-content -Path ./module/Game2026/config/gametiming.json | ConvertFrom-Json
        $WSJSONPacket = $WsEvent.Request.body| ConvertFrom-Json
            $serverSettings = Get-Content -Path "./data/server.json"  |ConvertFrom-Json
    $podeServer = $serverSettings.server
    #address this server can call itself on (a wildcard bind address is not a valid host)
    if ([string]::IsNullOrWhiteSpace($podeServer) -or ($podeServer -in @("*","+","0.0.0.0"))) {$selfHost = "localhost"} else {$selfHost = $podeServer}
    #music follows the music module (Modules page), not a server.json flag
    $musicOn = @(Get-PodeState -Name 'WZLoadedModules') -contains 'music'

        if($WSJSONPacket.type -match "arenastatus"){
            Write-Debug "ArenaStatus Obtained"
            Lock-PodeObject -Name 'FMSArenaStatusLock' -ScriptBlock{
                Set-PodeState -Name 'FMSArenaStatus' -Value $WsEvent.Request.body
            }
            $serverstate = Get-Content -path "./data/server.json"  | ConvertFrom-Json
            if ($serverstate.stacklight) {            
                Lock-PodeObject -Name "StackConfig" -ScriptBlock{
                    
                    $StackConfigData = Get-Content "./data/Stacklightconfig.json" | Convertfrom-Json
                    $StackStateRedIP = $StackConfigData.RedSCC
                    $StackStateBlueIP = $StackConfigData.BlueSCC
                    $StackStateMiddleIP = $StackConfigData.MiddleStack
                    $StackStateRed =Invoke-RestMethod -Uri ("http://"+$StackStateRedIP+$(if($StackConfigData.RedSCCPort){":"+$StackConfigData.RedSCCPort})+"/state")
                    $StackStateBlue =Invoke-RestMethod -Uri ("http://"+$StackStateBlueIP+$(if($StackConfigData.BlueSCCPort){":"+$StackConfigData.BlueSCCPort})+"/state")
                    $StackStateMiddle =Invoke-RestMethod -Uri ("http://"+$StackStateMiddleIP+$(if($StackConfigData.MiddleStackPort){":"+$StackConfigData.MiddleStackPort})+"/state")

                    

                    $FieldteamStatus = @{"B1"=$false;"B2"=$false;"B3"=$false;"R1"=$false;"R2"=$false;"R3"=$false;}
                    #driver station lights: off = robot linked, on = robot enabled, blink = no robot or bypassed
                    #a bypassed station counts as ready so 2-robot alliances still get the alliance-ready light
                    foreach ($pos in @("B1","B2","B3","R1","R2","R3")) {
                        $slot = $pos.Substring(1,1)
                        if ($pos.StartsWith("R")) {
                            $ctrlState = $StackStateRed
                            $ctrlBase = "http://"+$StackConfigData.RedSCC+":"+$StackConfigData.RedSCCPort
                        } else {
                            $ctrlState = $StackStateBlue
                            $ctrlBase = "http://"+$StackConfigData.BlueSCC+":"+$StackConfigData.BlueSCCPort
                        }
                        $stationData = $WSJSONPacket.data.AllianceStations.$pos
                        if ($stationData.Bypass -eq $true) {
                            $FieldteamStatus[$pos] = $true
                            $wanted = "blink"
                        } elseif ($stationData.DSConn.RobotLinked -eq $true) {
                            $FieldteamStatus[$pos] = $true
                            if ($stationData.DSConn.Enabled -eq $true) {$wanted = "on"} else {$wanted = "off"}
                        } else {
                            #no driver station, or driver station up but robot not linked
                            $wanted = "blink"
                        }
                        if ($ctrlState.mappings."ds_$slot" -ne $wanted) {
                            Invoke-RestMethod -uri ($ctrlBase+"/set/"+$slot+"/"+$wanted) -Method Post
                        }
                    }

                    #green: solid while a match runs, blink when the FMS can start a match, otherwise off
                    if (($WSJSONPacket.data.MatchState -gt 0) -and ($WSJSONPacket.data.MatchState -lt 6)) {$greenWanted = "on"}
                    elseif ($WSJSONPacket.data.CanStartMatch -eq $true) {$greenWanted = "blink"}
                    else {$greenWanted = "off"}
                    if ($StackStateMiddle.mappings.stack_green -ne $greenWanted) {
                        Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/5/"+$greenWanted) -Method Post #get Green Pin ID
                    }
                    #alliance ready lights: relay 1 is stack_red and relay 2 is stack_blue in the Pi firmware
                    if ($FieldteamStatus.R1 -and $FieldteamStatus.R2 -and $FieldteamStatus.R3) {
                        if ($StackStateMiddle.mappings.stack_red -notmatch "on") {
                            $StackStateMiddle.mappings.stack_Red = "on"
                            Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/1/on") -Method Post #get red Pin ID
                        }
                    }else {
                        if ($StackStateMiddle.mappings.stack_red -notmatch "off") {
                            $url = ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/1/off") 

                            Invoke-RestMethod -uri $url -Method Post  #get red Pin ID
                        }
                    }

                    if ($FieldteamStatus.B1 -and $FieldteamStatus.B2 -and $FieldteamStatus.B3) {
                        if ($StackStateMiddle.mappings.stack_blue -notmatch "on") {
                            Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/2/on") -Method Post  #get Blue Pin ID
                        }
                    }else {
                        if ($StackStateMiddle.mappings.stack_blue -notmatch "off") {
                            Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/2/off")  -Method Post #get blue Pin ID
                        }
                    }
                }
            }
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
            if ($serverSettings.stacklight) {
                Lock-PodeObject -name "StackState" -ScriptBlock {
                    $StackConfigData = Get-Content "./data/Stacklightconfig.json" | Convertfrom-Json
                    $StackStateMiddleIP = $StackConfigData.MiddleStack
                    $StackStateMiddle =Invoke-RestMethod -Uri ("http://"+$StackStateMiddleIP+$(if($StackConfigData.MiddleStackPort){":"+$StackConfigData.MiddleStackPort})+"/state")
                        $shifttiming = get-podestate -Name "Shifttiming"
                        if (!(($WSJSONPacket.data.MatchState -ge 3) -and ($WSJSONPacket.data.MatchState -le 5))) {
                            if($StackStateMiddle.mappings.hub_red  -notmatch "off"){
                                Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off") -Method Post
                                Write-host "Red hubs off"
                                #Code to enable both hubs for non ops
                            }
                            if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                                Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                                #Code to enable both hubs for no ops
                                Write-host "Blue hubs off"
                            }
                        }
                        #from Start of match to the transtion end
                        if (($gameSec -GT 0) -and ($gameSec -lT ($gametiming.transtionshiftend))) { 
                            if($StackStateMiddle.mappings.hub_red  -notmatch "on"){
                                Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/on") -Method Post
                                Write-host "Red hubs On"
                                #Code to enable both hubs for auto
                            }
                            if($StackStateMiddle.mappings.hub_blue -notmatch "on"){
                                Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/on") -Method Post
                                #Code to enable both hubs for auto
                                Write-host "Blue hubs On"
                            }
                            
                        }
                        #end of from Start
                        #from Transtionend to 3 second before end of first Shift
                        if (($gameSec -ge ($gametiming.transtionshiftend)) -and ($gameSec -lT ($gametiming.endshift1Warn))) {
                            if ($shifttiming.shift1 -match "blue"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off" ) -Method Post
                                    #Code to disable red hubs for shift1
                                    Write-host "Red hub active for Shift 1"
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "on"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/on") -Method Post
                                    #Code to enable Blue hubs for shift1
                                    write-host "Blue hub active for Shift 1"
                                    
                                }
                            }if ($shifttiming.shift1 -match "red"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "on"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/on" ) -Method Post
                                    #Code to enable red hubs for shift1
                                    Write-host " Red hubs active" 
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                                    #Code to disable Blue hubs for shift1
                                    write-host " Blue hubs active"
                                    
                                }
                            }
                            
                        }

                        #end of block
                        #3 Second before End First Shift to end of first shift
                        if (($gameSec -ge ($gametiming.endshift1Warn)) -and ($gameSec -lT ($gametiming.endshift1))) {
                            if ($shifttiming.shift1 -match "blue"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off" ) -Method Post
                                    #Code to disable red hubs for shift1
                                    
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "blink"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/blink") -Method Post
                                    #Code to enable Blue hubs for shift1
                                    
                                }
                            }if ($shifttiming.shift1 -match "red"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "blink"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/blink" ) -Method Post
                                    #Code to enable red hubs for shift1
                                    
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                                    #Code to disable Blue hubs for shift1
                                    
                                }
                            }
                            
                        }# End First Shift to  three sec before end of 2nd shift
                        if (($gameSec -ge ($gametiming.endshift1)) -and ($gameSec -lT ($gametiming.endshift2warn ))) {
                            if ($shifttiming.shift2 -match "blue"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off" ) -Method Post
                                    #Code to disable red hubs for shift1
                                    
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "on"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/on") -Method Post
                                    #Code to enable Blue hubs for shift1
                                    
                                }
                            }if ($shifttiming.shift2 -match "red"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "on"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/on" ) -Method Post
                                    #Code to enable red hubs for shift1
                                    
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                                    #Code to disable Blue hubs for shift1
                                    
                                }
                            }
                            
                        }#3 Second before End of 2nd Shift to end of 2nd shift
                        if (($gameSec -ge ($gametiming.endshift2warn)) -and ($gameSec -lT ($gametiming.endshift2))) {
                            if ($shifttiming.shift2 -match "blue"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off" ) -Method Post
                                    #Code to disable red hubs for shift1
                                    
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "blink"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/blink") -Method Post
                                    #Code to enable Blue hubs for shift1
                                    
                                }
                            }if ($shifttiming.shift2 -match "red"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "blink"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/blink" ) -Method Post
                                    #Code to enable red hubs for shift1
                                    
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                                    #Code to disable Blue hubs for shift1
                                    
                                }
                            }
                            
                        }# End 2rd Shift to  three sec before end of 3nd shift
                        if (($gameSec -ge ($gametiming.endshift2)) -and ($gameSec -lT ($gametiming.endshift3warn))) {
                            if ($shifttiming.shift3 -match "blue"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off" ) -Method Post
                                    #Code to disable red hubs for shift1
                                    
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "on"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/on") -Method Post
                                    #Code to enable Blue hubs for shift1
                                    
                                }
                            }if ($shifttiming.shift3 -match "red"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "on"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/on" ) -Method Post
                                    #Code to enable red hubs for shift1
                                    
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                                    #Code to disable Blue hubs for shift1
                                    
                                }
                            }
                            
                        }#3 Second before End 3rd Shift to end of 3rd shift
                        if (($gameSec -ge ($gametiming.endshift3warn)) -and ($gameSec -lT ($gametiming.endshift3))) {
                            if ($shifttiming.shift3 -match "blue"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off" ) -Method Post
                                    #Code to disable red hubs for shift1
                                    
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "blink"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/blink") -Method Post
                                    #Code to enable Blue hubs for shift1
                                    
                                }
                            }if ($shifttiming.shift3 -match "red"){
                                if($StackStateMiddle.mappings.hub_red  -notmatch "blink"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/blink" ) -Method Post
                                    #Code to enable red hubs for shift1
                                    
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                                    #Code to disable Blue hubs for shift1
                                    
                                }
                            }
                            
                        }# End 3rd Shift to  4th shift
                        #End 3rd shift to 3 seconds before end of 4th shift
                        if (($gameSec -ge ($gametiming.endshift3)) -and ($gameSec -lT ($gametiming.endshift4warn))) {
                            if ($shifttiming.shift4 -match "blue"){
                                if($StackStateMiddle.mappings.hub_red -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off") -Method Post
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "on"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/on") -Method Post
                                }
                            }
                            if ($shifttiming.shift4 -match "red"){
                                if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                                }
                                if($StackStateMiddle.mappings.hub_red -notmatch "on"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/on") -Method Post
                                }
                            }
                        }
                        #3 seconds before end of 4th shift to end of 4th shift
                        if (($gameSec -ge ($gametiming.endshift4warn)) -and ($gameSec -lT ($gametiming.endshift4))) {
                            if ($shifttiming.shift4 -match "blue"){
                                if($StackStateMiddle.mappings.hub_red -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off") -Method Post
                                }
                                if($StackStateMiddle.mappings.hub_blue -notmatch "blink"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/blink") -Method Post
                                }
                            }
                            if ($shifttiming.shift4 -match "red"){
                                if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                                }
                                if($StackStateMiddle.mappings.hub_red -notmatch "blink"){
                                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/blink") -Method Post
                                }
                            }
                        }
                        if (($gameSec -ge ($gametiming.endshift4))) {
                            if($StackStateMiddle.mappings.hub_red  -notmatch "on"){
                                Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/on" ) -Method Post
                                #Code to enable both hubs for auto
                            }
                            if($StackStateMiddle.mappings.hub_blue -notmatch "on"){
                                Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/on") -Method Post
                                #Code to enable both hubs for auto
                            }
                            
                        }
                }
            }
            Lock-PodeObject -Name 'FMSArenamatchtime' -ScriptBlock{
                $prevstate = $null
                $prevraw = get-podeState -Name 'FMSArenatimer'
                if ($null -ne $prevraw) {$prevstate = $prevraw | ConvertFrom-Json}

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
                        if ($prevstate.data.MatchState -eq  "6"){
                            $arena = get-podestate -name "arenarecorder"
                            $matchid = ($arena.data.MatchId)
                            $points = Get-PodeState -name "points"
                            $payload = @{ 'R1'=$arena.data.AllianceStations.R1.Team.Id;'R2'=$arena.data.AllianceStations.R2.Team.Id;'R3'=$arena.data.AllianceStations.R3.Team.Id;'B1'=$arena.data.AllianceStations.B1.Team.Id;'B2'=$arena.data.AllianceStations.B2.Team.Id;'B3'=$arena.data.AllianceStations.B3.Team.Id;'Points' = $points;}
                            if (!(Test-Path -Path ./log)) {New-Item -ItemType Directory -Path ./log | Out-Null}
                            $payload | convertto-JSON | Out-File -FilePath ./log/$matchid.json -Force
                            Set-PodeState -Name 'points' -Value @{ 'RedAuto' = 0;'blueauto' = 0;'Redtele' = 0;'bluetele' = 0;'redend' = 0;'blueend' = 0;'redAutoL1' = 0;'redTeleL1' = 0;'redTeleL2' = 0;'redTeleL3' = 0;'BlueAutoL1' = 0;'BlueTeleL1' = 0;'BlueTeleL2' = 0;'BlueTeleL3' = 0; 'redMinorFoul' = 0;'redMajorFoul' = 0; 'blueMinorFoul'=0;'blueMajorFoul' = 0; "mode"="nonops"} | Out-Null
                        }
                        $newstate = "PreMatch"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "1") { 
                        
                        $newstate = "StartMatch"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "2") {
                        $newstate = "WarmupPeriod"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "3") {
                        if ($musicOn) {
                            try {Invoke-RestMethod -uri "http://$selfHost/music/change-song" -Method Post -Body @{"player"="Gameon"} | Out-Null}
                            catch {Write-WZLog "Music change to Gameon failed: $($_.Exception.Message)" -Level Warning -Source 'fms'}
                        }

                        $newstate = "AutoPeriod"
                        Lock-PodeObject -Name "FMSArenaStatusLock" -ScriptBlock {
                            $payload = get-podestate -name "FMSArenaStatus" |convertfrom-JSON
                        set-podestate -name "arenarecorder" -value $payload
                        }
                    }elseif ($WSJSONPacket.data.MatchState -eq  "4") {
                        $newstate = "PausePeriod"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "5") {
                        $newstate = "TeleopPeriod"
                    }elseif ($WSJSONPacket.data.MatchState -eq  "6") {
                        if ($musicOn) {
                            try {Invoke-RestMethod -uri "http://$selfHost/music/change-song" -Method Post -Body @{"player"="Inbetween"} | Out-Null}
                            catch {Write-WZLog "Music change to Inbetween failed: $($_.Exception.Message)" -Level Warning -Source 'fms'}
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
                Set-PodeState -Name 'FMSArenatimer' -Value $WsEvent.Request.body
            }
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
            Set-PodeState -name "timerData" -Value $WSJSONPacket.data
       }
       else {
        write-host $WSJSONPacket.type
       }
       
}