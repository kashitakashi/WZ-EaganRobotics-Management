{
    # Pode task "WZHubLights": hub lights for the current part of the match.
    # Runs away from the FMS client, so a slow, broken or unplugged controller can never hold up
    # the match clock or scoring. Only one copy runs at a time. FMS messages that arrive while
    # it works are folded into one more pass over the newest state.
    $PSDefaultParameterValues = @{ 'Invoke-RestMethod:TimeoutSec' = 2 }
    while (Test-WZWork 'WZHubLights') {
        try {
            $gametiming = Get-Content -Path ./module/Game2026/config/gametiming.json | ConvertFrom-Json
            $WSJSONPacket = @{ data = (Get-PodeState -Name 'timerData') }
            #gametiming.json is in game time, see CAWebSocketClient.ps1
            $gameSec = $WSJSONPacket.data.MatchTimeSec
            if ($gameSec -ge ($gametiming.autoend + $gametiming.pause)) {$gameSec = $gameSec - $gametiming.pause}
            elseif ($gameSec -ge $gametiming.autoend) {$gameSec = $gametiming.autoend}
            $StackConfigData = Get-Content "./data/Stacklightconfig.json" | Convertfrom-Json
            $StackStateMiddleIP = $StackConfigData.MiddleStack
            $StackStateMiddle =Invoke-RestMethod -Uri ("http://"+$StackStateMiddleIP+$(if($StackConfigData.MiddleStackPort){":"+$StackConfigData.MiddleStackPort})+"/state")
                $shifttiming = get-podestate -Name "Shifttiming"
                if (!(($WSJSONPacket.data.MatchState -ge 3) -and ($WSJSONPacket.data.MatchState -le 5))) {
                    $gameSec = -1 #the clock still reads the end of the match, which would turn both hubs on again below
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
        catch { Write-WZLog "Hub lights not updated: $($_.Exception.Message)" -Level Warning -Source 'stacklight' }
    }
}
