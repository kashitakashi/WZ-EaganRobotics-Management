{
    #The FMS (Cheesy/Freezy Arena) has no test flag in arenaStatus. A test match is reported as
    #matchLoad Match.Type 0 (model.Test), and since it is never saved it has MatchId 0 in arenaStatus.
    #FMS messages are kept in state as the raw JSON text; before the FMS connects they can be a placeholder object
    function ConvertFrom-FMSState ($value) {
        if ($value -is [string]) {try {return ($value | ConvertFrom-Json)} catch {return $null}}
        return $value
    }
    function Get-FMSTestMatch {
        $loaded = ConvertFrom-FMSState (Get-PodeState -Name "FMSMatchLoad")
        if ($null -ne $loaded.data.Match.Type) {return ([int]$loaded.data.Match.Type -eq 0)}
        $status = ConvertFrom-FMSState (Get-PodeState -Name "FMSArenaStatus")
        if ($null -ne $status.data.MatchId) {return ([int]$status.data.MatchId -eq 0)}
        return $false
    }
    function Write-TestStateResponse ($testState) {
        $fmsTest = Get-FMSTestMatch
        Write-PodeJsonResponse @{
            "TestMode"     = [bool]$testState.TestMode
            "FMSTestMatch" = $fmsTest
            "Active"       = ([bool]$testState.TestMode -or $fmsTest)
        }
    }

    if ($webevent.method -eq "post") {
        Lock-PodeObject -Name "TestArenaLock" -ScriptBlock{
            $testState = Get-PodeState -Name "ArenaOverride"
            $currentPoints = Get-PodeState -Name "points"
            if($null -eq $testState){
                $testState=@{"TestMode" = $false}
            }

            if($webevent.data.value -match "True"){
                $testState.TestMode = $true
                $currentpoints.Mode = "test"
            }
            if($webevent.data.value -match "False"){
                $time = Get-PodeState -name "FMSArenatimer" | ConvertFrom-Json 
                $gametiming = Get-Content -Path ./module/Game2026/config/gametiming.json | ConvertFrom-Json
            if ($time.data.MatchState -eq 3) {
                $currentpoints.Mode  = "auto"
            }elseif (($time.data.MatchState -eq 5) -and($time.data.MatchTimeSec -lt ($gametiming.endshift4 + $gametiming.pause))) {
                $currentpoints.Mode  = "tele"
            }elseif (($time.data.MatchState -eq 5) -and($time.data.MatchTimeSec -ge ($gametiming.endshift4 + $gametiming.pause))) {
                $currentpoints.Mode  = "end"
            }
            else{
                $currentpoints.Mode  ="nonOps"
            }

                $testState.TestMode = $False
            }
        
            Write-TestStateResponse $testState
            Set-PodeState -Name "ArenaOverride" -Value $testState
            set-podestate -name "points" -value $currentpoints
        }

    }else{
        Lock-PodeObject -Name "TestArenaLock" -ScriptBlock{
            $testState = Get-PodeState -Name "ArenaOverride"
            if($null -eq $testState){
                $testState=@{"TestMode" = $false}
            }
            Write-TestStateResponse $testState
        }
    
        }
}