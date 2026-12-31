# Stand-in for everything the server talks to on the field, on one loopback address:
#   <Ip>:8080/match_play/websocket   FMS (Cheesy Arena)
#   <Ip>:9100                        stack light controllers (all three) and Beefweb
# Control:
#   POST <Ip>:9100/mock/emit         send the body to every connected FMS client
#   POST <Ip>:9100/mock/delay/:ms    answer device calls this slowly
#   POST <Ip>:9100/mock/break        answer every device call with an error
#   GET  <Ip>:9100/mock/calls        device calls so far
param([Parameter(Mandatory)][string]$Ip, [int]$DelayMs = 0, [int]$Threads = 8)
Import-Module Pode -MaximumVersion 2.99.99
# -Threads 1 sends FMS messages strictly in order
Start-PodeServer -Threads $Threads {
    Add-PodeEndpoint -Address $Ip -Port 8080 -Protocol Ws -Name fms
    Add-PodeEndpoint -Address $Ip -Port 9100 -Protocol Http -Name devices
    New-PodeLoggingMethod -Terminal | Enable-PodeErrorLogging
    Set-PodeState -Name delay -Value $DelayMs | Out-Null
    # wrapped in a hashtable, because Set-PodeState unrolls a bare collection
    Set-PodeState -Name calls -Value @{ list = [System.Collections.Concurrent.ConcurrentQueue[string]]::new() } | Out-Null
    Set-PodeState -Name broken -Value $false | Out-Null
    Set-PodeState -Name lights -Value @{ map = [hashtable]::Synchronized(@{}) } | Out-Null

    Add-PodeMiddleware -Name Device -ScriptBlock {
        if ($WebEvent.Path -notlike '/mock*') {
            (Get-PodeState -Name calls).list.Enqueue("$($WebEvent.Method) $($WebEvent.Path)")
            $ms = Get-PodeState -Name delay
            if ($ms -gt 0) { Start-Sleep -Milliseconds $ms }
            if (Get-PodeState -Name broken) { Set-PodeResponseStatus -Code 500 -NoErrorPage; return $false }
        }
        return $true
    }

    Add-PodeRoute -EndpointName devices -Method Get -Path '/mock/ready' -ScriptBlock { Write-PodeTextResponse 'ok' }
    Add-PodeRoute -EndpointName devices -Method Get -Path '/mock/calls' -ScriptBlock {
        Write-PodeJsonResponse -Value @{ calls = @((Get-PodeState -Name calls).list.ToArray()) }
    }
    Add-PodeRoute -EndpointName devices -Method Post -Path '/mock/delay/:ms' -ScriptBlock {
        Set-PodeState -Name delay -Value ([int]$WebEvent.Parameters['ms']) | Out-Null
    }
    Add-PodeRoute -EndpointName devices -Method Post -Path '/mock/break' -ScriptBlock { Set-PodeState -Name broken -Value $true | Out-Null }
    Add-PodeRoute -EndpointName devices -Method Post -Path '/mock/emit' -ContentType 'text/plain' -ScriptBlock {
        Send-PodeSignal -Value $WebEvent.Request.Body
    }

    # stack light controller firmware
    Add-PodeRoute -EndpointName devices -Method Get -Path '/state' -ScriptBlock {
        $m = @{ ds_1 = 'off'; ds_2 = 'off'; ds_3 = 'off'; stack_red = 'off'; stack_blue = 'off'; stack_green = 'off'; hub_red = 'off'; hub_blue = 'off' }
        $lights = (Get-PodeState -Name lights).map
        foreach ($k in @($lights.Keys)) { $m[$k] = $lights[$k] }
        Write-PodeJsonResponse -Value @{ mappings = $m }
    }
    Add-PodeRoute -EndpointName devices -Method Post -Path '/set/:relay/:state' -ScriptBlock {
        $name = @{ '7' = 'hub_red'; '8' = 'hub_blue'; '5' = 'stack_green' }[$WebEvent.Parameters['relay']]
        if ($name) { (Get-PodeState -Name lights).map[$name] = $WebEvent.Parameters['state'] }
        Write-PodeJsonResponse -Value @{ ok = $true }
    }

    # Beefweb
    Add-PodeRoute -EndpointName devices -Method Get -Path '/api/playlists' -ScriptBlock {
        $i = 0
        Write-PodeJsonResponse -Value @{ playlists = @('WalkIn', 'Gamestartup', 'TeamIntro', 'GameOn', 'Inbetween', 'CrowdRally', 'Walkout' |
                    ForEach-Object { $i++; @{ id = "p$i"; title = $_; itemCount = 3 } }) }
    }
    Add-PodeRoute -EndpointName devices -Method Get -Path '/api/playlists/:id/items/:range' -ScriptBlock {
        Write-PodeJsonResponse -Value @{ playlistItems = @{ totalCount = 3; items = @() } }
    }
    Add-PodeRoute -EndpointName devices -Method Post -Path '/api/player/play/:id/:index' -ScriptBlock { Set-PodeResponseStatus -Code 204 }
}
