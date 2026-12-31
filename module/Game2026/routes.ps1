# Game2026 module routes - loaded automatically by WZ-Server-Core.ps1

Add-PodeRouteGroup -Path "/api/arena" -Routes {
    Add-PodeRoute -Method get,Post -Path "/points/:team/:score" -FilePath "./module/Game2026/routes/API/ArenaScoring.ps1"
    Add-PodeRoute -Method get -Path "/score" -FilePath "./module/Game2026/routes/API/score.ps1"
    Add-PodeRoute -Method get,post -Path "/scorekeeper" -ContentType 'application/json' -filepath "./module/Game2026/routes/API/scorekeeper.ps1"

    Add-PodeRoute -Method Get -Path "/Shifttiming" -scriptblock{
        $shifts = get-podestate -Name "Shifttiming"
        $time = get-PodeState -name "timerData"
        $gametiming = get-content -path "./module/Game2026/config/gametiming.json" |ConvertFrom-Json
        #game time: the FMS clock keeps running through the auto->teleop pause
        $gameSec = $time.MatchTimeSec
        if ($gameSec -ge ($gametiming.autoend + $gametiming.pause)) {$gameSec = $gameSec - $gametiming.pause}
        elseif ($gameSec -ge $gametiming.autoend) {$gameSec = $gametiming.autoend}
        if (($gameSec -ge 1) -and ($gameSec -lT ($gametiming.autoend))) {
            $currentShift = "Auto"
        }
        if (($gameSec -ge ($gametiming.autoend)) -and ($gameSec -lT ($gametiming.transtionshiftend))) {
            $currentShift = "Teleop"
        }
        if (($gameSec -ge ($gametiming.transtionshiftend)) -and ($gameSec -lT ($gametiming.endshift1))) {
            $currentShift = "shift1"
        }
        if (($gameSec -ge ($gametiming.endshift1)) -and ($gameSec -lT ($gametiming.endshift2))) {
            $currentShift = "shift2"
        }
        if (($gameSec -ge ($gametiming.endshift2)) -and ($gameSec -lT ($gametiming.endshift3))) {
            $currentShift = "shift3"
        }
        if (($gameSec -ge ($gametiming.endshift3)) -and ($gameSec -lT ($gametiming.endshift4))) {
            $currentShift = "shift4"
        }
        if (($gameSec -ge ($gametiming.endshift4))) {
            $currentShift = "endgame"
        }

        Write-PodeJsonResponse -Value @{"currentshift"=$currentShift;"shift1"=$shifts.shift1;"shift2"=$shifts.shift2;"shift3"=$shifts.shift3;"shift4"=$shifts.shift4;}
    }

    Add-PodeRouteGroup -Path "/Stack" -Routes{
        Add-PodeRoute -Path "/state" -Method Get -ScriptBlock{
            Lock-PodeObject -Name "ConfigStateLock" -ScriptBlock {Write-PodeJsonResponse (Get-PodeState -Name "StackState")}
        }
        add-poderoute -Path "/update" -Method post -FilePath "./module/Game2026/routes/API/Arena_stackForceUpdate.ps1"
    }

    add-Poderoute -method get -path "/reset" -scriptblock {
        #locked, so points arriving right now cannot put the old score back
        Lock-PodeObject -Name "points" -ScriptBlock { Set-PodeState -Name 'points' -Value @{ 'RedAuto' = 0;'blueauto' = 0;'Redtele' = 0;'bluetele' = 0;'redend' = 0;'blueend' = 0;'redAutoL1' = 0;'redTeleL1' = 0;'redTeleL2' = 0;'redTeleL3' = 0;'BlueAutoL1' = 0;'BlueTeleL1' = 0;'BlueTeleL2' = 0;'BlueTeleL3' = 0; 'redMinorFoul' = 0;'redMajorFoul' = 0; 'blueMinorFoul'=0;'blueMajorFoul' = 0; "mode"="nonops"} | Out-Null }
    }
}
