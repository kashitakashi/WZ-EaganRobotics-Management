{
    # Pode task "WZMusicChange": plays the music slot in state WZMusicWanted.
    # Runs away from the FMS client, so a hanging music player cannot hold up the match clock.
    while (Test-WZWork 'WZMusicChange') {
        $player = Get-PodeState -Name 'WZMusicWanted'
        try {
            #address this server can call itself on (a wildcard bind address is not a valid host)
            $selfHost = (Get-Content -Path "./data/server.json" -Raw | ConvertFrom-Json).server
            if ([string]::IsNullOrWhiteSpace($selfHost) -or ($selfHost -in @("*","+","0.0.0.0"))) {$selfHost = "localhost"}
            Invoke-RestMethod -uri "http://$selfHost/music/change-song" -Method Post -Body @{"player"=$player} -TimeoutSec 30 | Out-Null
        }
        catch { Write-WZLog "Music change to $player failed: $($_.Exception.Message)" -Level Warning -Source 'fms' }
    }
}
