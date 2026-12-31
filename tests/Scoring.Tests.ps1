# Load and concurrency on the scoring API and the displays, without an FMS.
Describe 'Scoring and displays under load' {
    BeforeAll {
        . $PSScriptRoot/support/Harness.ps1
        $server = Start-WZServer -Ip 127.10.1.1
        $api = "$($server.Url)/api/arena"
    }
    AfterAll { Stop-WZServer $server }

    It '<_> answers before the FMS has sent anything' -ForEach 'AudianceDisplay', 'FullScreenDisplay', 'Shifttiming', 'team/R1', 'bypass/R1', 'station/R1', 'score', 'scorekeeper' {
        (Invoke-Req "$api/$_").Code | Should -Be 200
    }

    It 'turns test mode off before the FMS has sent anything' {
        Set-TestMode $server $true
        Set-TestMode $server $false
        (Invoke-Req "$api/test").Json.TestMode | Should -BeFalse
    }

    Context 'in test mode' {
        BeforeEach { Set-TestMode $server $true; Invoke-Req "$api/reset" | Out-Null }

        It 'counts every one of 600 simultaneous points' {
            $r = Invoke-Burst @(1..300 | ForEach-Object { @{ Url = "$api/points/red/1"; Method = 'POST' }; @{ Url = "$api/points/blue/2"; Method = 'POST' } })
            $r.Codes[200] | Should -Be 600
            $p = Get-Points $server
            $p.Redtele | Should -Be 300
            $p.bluetele | Should -Be 600
        }

        It 'counts every one of 200 simultaneous foul presses' {
            $r = Invoke-Burst @(1..100 | ForEach-Object { foreach ($e in 'redFoulAdd', 'blueTFoulAdd') { @{ Url = "$api/scorekeeper"; Method = 'POST'; Body = "{`"element`":`"$e`"}" } } })
            $r.Failed | Should -Be 0
            $p = Get-Points $server
            $p.redMinorFoul | Should -Be 100
            $p.blueMajorFoul | Should -Be 100
        }

        It 'keeps displays working while points pour in' {
            $r = Invoke-Burst @(1..150 | ForEach-Object {
                    @{ Url = "$api/points/red/1"; Method = 'POST' }
                    foreach ($u in 'AudianceDisplay', 'FullScreenDisplay', 'Shifttiming', 'scorekeeper', 'station/B2') { @{ Url = "$api/$u" } }
                })
            Write-Host "      $($r.Count) requests, 95% within $($r.P95) ms, slowest $($r.Max) ms"
            $r.Failed | Should -Be 0
            $r.P95 | Should -BeLessThan 3000
            (Get-Points $server).Redtele | Should -Be 150
        }

        It 'does not bring back the old score when points arrive during a reset' {
            $back = 0
            foreach ($round in 1..15) {
                Invoke-Req "$api/points/red/500" POST | Out-Null
                # zero-point posts read and save the score but must never change it
                Invoke-Burst @(1..40 | ForEach-Object { if ($_ -eq 20) { @{ Url = "$api/reset" } } else { @{ Url = "$api/points/red/0"; Method = 'POST' } } }) | Out-Null
                if ((Get-Points $server).Redtele -ne 0) { $back++; Invoke-Req "$api/reset" | Out-Null }
            }
            $back | Should -Be 0
        }

        It 'refuses <_> and leaves the score alone' -ForEach 'red/abc', 'red/1.5', 'red/99999999999', 'green/5' {
            Invoke-Req "$api/points/red/7" POST | Out-Null
            (Invoke-Req "$api/points/$_" POST).Code | Should -Be 400
            (Get-Points $server).Redtele | Should -Be 7
        }

        It 'keeps the match mode in the score after a reset' {
            (Get-Points $server).mode | Should -Not -BeNullOrEmpty
        }
    }

    It 'does not count points outside a match' {
        Set-TestMode $server $false
        Invoke-Req "$api/reset" | Out-Null
        Invoke-Burst @(1..50 | ForEach-Object { @{ Url = "$api/points/red/1"; Method = 'POST' } }) | Out-Null
        (Get-Points $server).Redtele | Should -Be 0
    }
}
