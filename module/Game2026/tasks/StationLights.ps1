{
    # Pode task "WZStationLights": driver station, alliance ready and ready-to-start lights.
    # Runs away from the FMS client, so a slow, broken or unplugged controller can never hold up
    # the match clock or scoring. Only one copy runs at a time. FMS messages that arrive while
    # it works are folded into one more pass over the newest state.
    $PSDefaultParameterValues = @{ 'Invoke-RestMethod:TimeoutSec' = 2 }
    while (Test-WZWork 'WZStationLights') {
        try {
            $WSJSONPacket = Get-PodeState -Name 'FMSArenaStatus' | ConvertFrom-Json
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
        catch { Write-WZLog "Station lights not updated: $($_.Exception.Message)" -Level Warning -Source 'stacklight' }
    }
}
