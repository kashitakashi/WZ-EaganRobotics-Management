# The FMS or this server going away and coming back.
Describe 'FMS connection' {
    BeforeAll {
        . $PSScriptRoot/support/Harness.ps1
        # started before its FMS on purpose
        $server = Start-WZServer -Ip 127.10.5.1 -FieldIp 127.10.5.2 -ModulesOff music
        $api = "$($server.Url)/api/arena"
        $field = Start-MockField -Ip 127.10.5.2
        function Wait-State([int]$State, [double]$Seconds = 20) {
            Wait-Until { Send-MatchTime $field $State 5; Start-Sleep -Milliseconds 200; (Get-MatchState $server) -eq $State } $Seconds
        }
    }
    AfterAll { Stop-WZServer $server; Stop-Field $field }

    It 'connects by itself when the FMS starts after the server' { Wait-State 0 | Should -BeTrue }

    It 'connects again after the FMS restarts, and does not carry the score into the next match' {
        Send-ArenaStatus $field 4
        Wait-State 3 | Should -BeTrue
        Invoke-Req "$api/points/red/12" POST | Out-Null
        (Get-Points $server).RedAuto | Should -Be 12
        Stop-Field $field
        Start-Sleep 1
        $new = Start-MockField -Ip 127.10.5.2
        $field.Process = $new.Process; $field.Log = $new.Log   # so AfterAll stops this one
        Wait-State 0 | Should -BeTrue
        (Get-Points $server).RedAuto | Should -Be 0
        (Get-Content "$($server.Dir)/log/4.json" -Raw | ConvertFrom-Json).Points.RedAuto | Should -Be 12
    }

    It 'starts again after a reload that saved the state of a match, and connects' {
        Restart-InPlace $server '/pode/reload' | Should -BeTrue
        Wait-State 5 | Should -BeTrue
    }
}
