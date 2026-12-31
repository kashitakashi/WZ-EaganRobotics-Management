{
    Lock-PodeObject -Name "StackState" -ScriptBlock {
        $StackConfigData = Get-Content "./data/Stacklightconfig.json" | Convertfrom-Json
        $StackStateMiddleIP = $StackConfigData.MiddleStack
        $StackStateMiddle =Invoke-RestMethod -Uri ("http://"+$StackStateMiddleIP+$(if($StackConfigData.MiddleStackPort){":"+$StackConfigData.MiddleStackPort})+"/state")
        $shifttiming = get-podestate -Name "Shifttiming"
        $time = Get-PodeState -name "timerData"
        $gametiming = Get-Content -Path ./module/Game2026/config/gametiming.json | ConvertFrom-Json
        $gameSec = $time.MatchTimeSec
        if ($gameSec -ge ($gametiming.autoend + $gametiming.pause)) {$gameSec = $gameSec - $gametiming.pause}
        elseif ($gameSec -ge $gametiming.autoend) {$gameSec = $gametiming.autoend}


        $shifttiming = get-podestate -Name "Shifttiming"
        if (!(($time.MatchState -ge 3) -and ($time.MatchState -le 5))) {
            $gameSec = -1 #the clock still reads the end of the match, which would turn both hubs on again below
            if($StackStateMiddle.mappings.hub_red  -notmatch "off"){
                Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off") -Method Post
                Write-host "Red hubs off for non ops"
                #Code to enable both hubs for non ops
            }
            if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                #Code to enable both hubs for no ops
                Write-host "Blue hubs off non ops"
            }                    
        }
        #from Start of match to the transtion end
        if (($gameSec -GT 0) -and ($gameSec -lT ($gametiming.transtionshiftend))) { 
            if($StackStateMiddle.mappings.hub_red  -notmatch "on"){
                Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/on") -Method Post
                Write-host "Red hubs On for Start of match"
                #Code to enable both hubs for auto
            }
            if($StackStateMiddle.mappings.hub_blue -notmatch "on"){
                Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/on") -Method Post
                #Code to enable both hubs for auto
                Write-host "Blue hubs On for start of match"
            }
            
        }
        #end of from Start
        #from Transtionend to 3 second before end of first Shift
        if (($gameSec -ge ($gametiming.transtionshiftend)) -and ($gameSec -lT ($gametiming.endshift1Warn))) {
            if ($shifttiming.shift1 -match "blue"){
                if($StackStateMiddle.mappings.hub_red  -notmatch "off"){
                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off" ) -Method Post
                    #Code to disable red hubs for shift1
                    Write-host "Red hub off for Shift 1"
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
                    Write-host " Red hubs on for shift one" 
                }
                if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                    #Code to disable Blue hubs for shift1
                    write-host " Blue hubs off for shift one"
                    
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
                    Write-host " Red hubs off for end shift one" 

                    
                }
                if($StackStateMiddle.mappings.hub_blue -notmatch "blink"){
                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/blink") -Method Post
                    #Code to enable Blue hubs for shift1
                   Write-host " Blue hubs Blinking for end shift one" 

                    
                }
            }if ($shifttiming.shift1 -match "red"){
                if($StackStateMiddle.mappings.hub_red  -notmatch "blink"){
                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/blink" ) -Method Post
                    #Code to enable red hubs for shift1
                                       Write-host " Red hubs Blinking for end shift one" 

                }
                if($StackStateMiddle.mappings.hub_blue -notmatch "off"){
                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/8/off") -Method Post
                    #Code to disable Blue hubs for shift1
                                       Write-host " Blue hubs off for end shift one" 

                }
            }
            
        }# End First Shift to  three sec before end of 2nd shift
        if (($gameSec -ge ($gametiming.endshift1)) -and ($gameSec -lT ($gametiming.endshift2warn ))) {
            if ($shifttiming.shift2 -match "blue"){
                if($StackStateMiddle.mappings.hub_red  -notmatch "off"){
                    Invoke-RestMethod -uri ("http://"+$StackConfigData.MiddleStack+":"+$StackConfigData.MiddleStackPort +"/set/7/off" ) -Method Post
                    #Code to disable red hubs for shift2
                                       Write-host " red hubs off for end shift one" 

                    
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
    Write-WZLog "forced update completed" -Source 'stacklight'
}