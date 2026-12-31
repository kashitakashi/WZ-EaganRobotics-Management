# Settings files, log downloads and reloads under simultaneous use.
Describe 'Admin and setup under load' {
    BeforeAll {
        . $PSScriptRoot/support/Harness.ps1
        $server = Start-WZServer -Ip 127.10.4.1
        $url = $server.Url
    }
    AfterAll { Stop-WZServer $server }

    It 'opens every page linked in the menu' {
        $home0 = (Invoke-Req "$url/").Text
        $links = @([regex]::Matches($home0, 'href="(/[^"#]*)"').Groups | Where-Object Name -eq 1 | ForEach-Object Value | Where-Object { $_ -notmatch '\.(css|js|png|ico|webmanifest)$' } | Select-Object -Unique)
        $links.Count | Should -BeGreaterThan 10
        $bad = foreach ($l in $links) { $c = (Invoke-Req "$url$l").Code; if ($c -ne 200) { "$l=$c" } }
        $bad | Should -BeNullOrEmpty
    }

    It 'keeps all 20 rules saved at once' {
        $r = Invoke-Burst @(1..20 | ForEach-Object { @{ Url = "$url/arena/rules"; Method = 'POST'; Body = "{`"RuleID`":`"G$(400 + $_)`",`"Short`":`"s`",`"Ranking`":`"1`",`"Enhanced`":`"0`",`"Visability`":`"false`"}" } })
        $r.Failed | Should -Be 0
        @((Get-Content "$($server.Dir)/data/GameRules.json" -Raw | ConvertFrom-Json).PSObject.Properties).Count | Should -Be 20
    }

    It 'never loses a kiosk registered while the list is being read' {
        # 127.10.4.9 refuses connections at once, so the check of each kiosk is quick
        $reqs = 1..15 | ForEach-Object {
            @{ Url = "$url/api/kiosk/register"; Method = 'POST'; Body = "{`"name`":`"k$_`",`"host`":`"127.10.4.9`",`"port`":$(9000 + $_)}" }
            1..4 | ForEach-Object { @{ Url = "$url/api/kiosk/list" } }
        }
        (Invoke-Burst $reqs).Failed | Should -Be 0
        @((Get-Content "$($server.Dir)/data/freekiosk.json" -Raw | ConvertFrom-Json).kiosks).Count | Should -Be 15
    }

    It 'saves stack light addresses from many pages at once and leaves a valid file' {
        $r = Invoke-Burst @(1..40 | ForEach-Object { @{ Url = "$url/api/arena/Stack/config"; Method = 'POST'; Body = "{`"BlueSCC`":`"10.0.0.$_`",`"RedSCC`":`"r`",`"MiddleStack`":`"m`"}" }; @{ Url = "$url/api/arena/Stack/config" } })
        $r.Failed | Should -Be 0
        (Get-Content "$($server.Dir)/data/Stacklightconfig.json" -Raw | ConvertFrom-Json).RedSCC | Should -Be 'r'
        { Get-Content "$($server.Dir)/data/state.json" -Raw | ConvertFrom-Json -ErrorAction Stop } | Should -Not -Throw
    }

    It 'serves a saved match but nothing outside log/' {
        '{"R1":101}' | Set-Content "$($server.Dir)/log/55.json"
        '{"API":"secret-key"}' | Set-Content "$($server.Dir)/data/Nexus.json"
        (Invoke-Req "$url/arena/log/55.json").Json.R1 | Should -Be 101
        foreach ($p in '..%2Fdata%2FNexus.json', '..%5Cdata%5CNexus.json', '%2e%2e%2fdata%2fNexus.json') {
            (Invoke-Req "$url/arena/log/$p").Text | Should -Not -Match 'secret-key'
        }
    }

    It '<_> restarts the server without an FMS' -ForEach '/pode/reload', '/pode/reset' {
        Remove-Item "$($server.Dir)/data/state.json" -ErrorAction SilentlyContinue
        Restart-InPlace $server $_ | Should -BeTrue
    }
}

Describe 'A damaged data/state.json' {
    BeforeAll { . $PSScriptRoot/support/Harness.ps1 }
    AfterAll { Stop-WZServer $server }
    It 'does not keep the server from starting' {
        $script:server = Start-WZServer -Ip 127.10.4.3 -ModulesOff music -SavedState '{"cut off'
        (Invoke-Req "$($server.Url)/api/arena/scorekeeper").Code | Should -Be 200
        @(Get-ChildItem "$($server.Dir)/data" -Filter 'state.bad-*.json').Count | Should -Be 1
    }
}
