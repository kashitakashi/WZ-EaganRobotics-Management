# The tests shared by SlowMusic, SlowLights and BrokenLights: a device that hangs or fails must
# never hold up the match clock or scoring. $Fault is a control path of MockField.ps1.
param([string]$Name, [int]$Host4, [string[]]$ModulesOff = @(), [bool]$Stack, [string]$Fault)
Describe $Name -ForEach @{ Host4 = $Host4; Off = $ModulesOff; Stack = $Stack; Fault = $Fault } {
    BeforeAll {
        . $PSScriptRoot/Harness.ps1
        $field = Start-MockField -Ip "127.10.3.$($Host4 + 1)"
        $server = Start-WZServer -Ip "127.10.3.$Host4" -FieldIp $field.Ip -ModulesOff $Off -Settings @{ stacklight = $Stack }
        $api = "$($server.Url)/api/arena"
        Connect-Fms $server $field | Should -BeTrue
        Send-ArenaStatus $field 1
        Start-Sleep 1
        Invoke-Req "http://$($field.Ip):9100/mock/$Fault" POST | Out-Null
    }
    AfterAll { Stop-WZServer $server; Stop-Field $field }

    It 'still starts the match at once' {
        Send-MatchTime $field 3 0
        Wait-Until { (Get-MatchState $server) -eq 3 } 3 50 | Should -BeTrue
    }

    It 'still counts auto fuel and follows the clock' {
        $late = 0
        foreach ($sec in 1..8) {
            Send-ArenaStatus $field 1 3
            Send-MatchTime $field 3 $sec
            Invoke-Req "$api/points/red/1" POST | Out-Null
            if (-not (Wait-Until { (Invoke-Req "$api/AudianceDisplay").Json.matchtimer -eq $sec } 3 50)) { $late++ }
            Start-Sleep -Milliseconds 300
        }
        $late | Should -Be 0
        (Get-Points $server).RedAuto | Should -Be 8
    }

    It 'still answers the displays' {
        $r = Invoke-Burst @(1..60 | ForEach-Object { @{ Url = "$api/AudianceDisplay" }; @{ Url = "$api/station/R1" } })
        $r.Failed | Should -Be 0
        $r.P95 | Should -BeLessThan 3000
    }
}
