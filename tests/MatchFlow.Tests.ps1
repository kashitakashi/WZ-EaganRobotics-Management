# Whole matches driven by a mock FMS.
Describe 'Match flow with an FMS' {
    BeforeAll {
        . $PSScriptRoot/support/Harness.ps1
        $field = Start-MockField -Ip 127.10.2.2 -Threads 1
        $server = Start-WZServer -Ip 127.10.2.1 -FieldIp 127.10.2.2 -Settings @{ stacklight = $true }
        $api = "$($server.Url)/api/arena"
        Connect-Fms $server $field | Should -BeTrue

        # Sends one matchTime and waits until the server has it
        function Step([int]$State, [int]$Sec) {
            Send-MatchTime $field $State $Sec
            Wait-Until { (Invoke-Req "$api/AudianceDisplay").Json.matchtimer -ne $null -and (Get-MatchState $server) -eq $State } 10 30 | Should -BeTrue
            Start-Sleep -Milliseconds 150
        }
        function Add-Fuel([string]$Alliance, [int]$Count) { Invoke-Burst @(1..$Count | ForEach-Object { @{ Url = "$api/points/$Alliance/1"; Method = 'POST' } }) | Out-Null }
        function Get-Calls { @((Invoke-Req "http://$($field.Ip):9100/mock/calls").Json.calls) }
        function Complete-Match([int]$Id, [int]$Fuel) {
            Send-ArenaStatus $field $Id
            Step 0 0; Step 3 1; Add-Fuel red $Fuel; Step 4 20; Step 5 23; Step 6 163; Step 0 0
        }
    }
    AfterAll { Stop-WZServer $server; Stop-Field $field }

    It 'scores a whole match, saves it and resets' {
        Send-ArenaStatus $field 7
        Step 0 0
        Step 3 1;  Add-Fuel red 30; Add-Fuel blue 10      # red leads auto: blue has shifts 1 and 3
        Step 4 20
        Step 5 23; Add-Fuel red 5;  Add-Fuel blue 5       # transition: both count
        Step 5 40; Add-Fuel red 9;  Add-Fuel blue 4       # shift 1: only blue counts
        Step 5 65; Add-Fuel red 3;  Add-Fuel blue 9       # shift 2: only red counts
        Step 5 140; Add-Fuel red 2; Add-Fuel blue 1       # end game: both count
        $p = Get-Points $server
        @($p.RedAuto, $p.blueauto, $p.Redtele, $p.bluetele, $p.redend, $p.blueend) | Should -Be @(30, 10, 8, 9, 2, 1)
        Step 6 163
        Step 0 0
        (Get-Points $server).RedAuto | Should -Be 0
        $saved = @(Get-ChildItem "$($server.Dir)/log" -Filter '7*.json')
        $saved.Count | Should -Be 1
        $saved = Get-Content $saved[0] -Raw | ConvertFrom-Json
        $saved.R1 | Should -Be 101
        $saved.Points.RedAuto | Should -Be 30
    }

    It 'sets the hub lights and the music for the match' {
        Wait-Until { (Get-Calls) -contains 'post /set/7/on' } 5 | Should -BeTrue
        Wait-Until { (Get-Calls) -like 'post /api/player/play/p4/*' } 5 | Should -BeTrue
        Wait-Until { (Get-Calls) -like 'post /api/player/play/p5/*' } 5 | Should -BeTrue
    }

    It 'keeps the hub lights off after the match' {
        Step 3 1; Step 5 140
        Wait-Until { (Invoke-Req "http://$($field.Ip):9100/state").Json.mappings.hub_red -eq 'on' } 5 | Should -BeTrue
        foreach ($i in 1..4) {
            Step 6 163
            Wait-Until { (Invoke-Req "http://$($field.Ip):9100/state").Json.mappings.hub_red -eq 'off' } 3 | Should -BeTrue
            Start-Sleep -Milliseconds 300
            (Invoke-Req "http://$($field.Ip):9100/state").Json.mappings.hub_red | Should -Be 'off'
        }
        Step 0 0
    }

    It 'keeps the first result when a match is played again' {
        Complete-Match 8 11
        Complete-Match 8 22
        $fuel = Get-ChildItem "$($server.Dir)/log" -Filter '8*.json' | ForEach-Object { (Get-Content $_ -Raw | ConvertFrom-Json).Points.RedAuto } | Sort-Object
        $fuel | Should -Be @(11, 22)
    }

    It 'leaves the music alone when automation is off' {
        Invoke-Req "$($server.Url)/music/update-automation" POST @{ automation = $false } | Out-Null
        Start-Sleep 1
        $before = @((Get-Calls) -like 'post /api/player/play/*').Count
        Complete-Match 9 1
        Start-Sleep 2
        Invoke-Req "$($server.Url)/music/update-automation" POST @{ automation = $true } | Out-Null
        @((Get-Calls) -like 'post /api/player/play/*').Count | Should -Be $before
    }

    It 'ends on the newest clock after bursts of 40 messages' {
        $wrong = 0
        foreach ($round in 1..5) {
            # one request makes the mock send each message in order, as fast as it can
            foreach ($s in 1..40) { Send-MatchTime $field 5 (30 + $s) }
            # it may take a moment to work through them, but must then stay on the last one
            $ok = Wait-Until { (Invoke-Req "$api/AudianceDisplay").Json.matchtimer -eq 67 } 8
            Start-Sleep -Milliseconds 300
            if (-not $ok -or (Invoke-Req "$api/AudianceDisplay").Json.matchtimer -ne 67) { $wrong++ }
        }
        $wrong | Should -Be 0
        Step 6 163; Step 0 0
    }

    It 'survives junk from the FMS' {
        foreach ($d in @{}, @{ MatchState = $null; MatchTimeSec = $null }, 'text') { Send-Fms $field 'matchTime' $d }
        Send-Fms $field 'arenaStatus' @{ AllianceStations = $null }
        Send-Fms $field 'somethingNew' @{ x = 1 }
        Start-Sleep -Milliseconds 500
        foreach ($u in 'AudianceDisplay', 'FullScreenDisplay', 'team/R1', 'station/R1', 'Shifttiming') { (Invoke-Req "$api/$u").Code | Should -Be 200 }
        Send-ArenaStatus $field 10
        Step 3 1; Step 0 0
    }
}
