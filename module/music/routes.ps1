# Music module routes - loaded automatically by WZ-Server-Core.ps1
# Runs inside the Pode server scriptblock, so $serverSettings / $podeServer are available.

Add-PodeRouteGroup -Path '/api' -Routes {
    Add-PodeRoute -Method get -Path "/Music" -ScriptBlock {
        Lock-PodeObject -Name "currentlyplayingLock" -CheckGlobal -ScriptBlock{
            $payload = Get-PodeState -Name "currentlyplaying"
            Write-PodeJsonResponse -Value $payload
        }
    }
    Add-PodeRoute -Method Get,Post -Path "/music/playlists" -FilePath "./module/music/api/music-playlists.ps1"
    Add-PodeRoute -Method get -Path "/Music/automation" -ScriptBlock {
        Lock-PodeObject -Name "PlayerAutomationLock" -CheckGlobal -ScriptBlock{
            $payload = Get-PodeState -Name "AutomationStatus"
            Write-PodeJsonResponse -Value $payload
        }
    }
}

# Music player setup page, always registered so the menu link works
Add-PodeRoute -Method Post,get -Path '/setup' -ScriptBlock {
    if ($webevent.method -eq "post") {
        Lock-PodeObject -Name "PlayerConfigLock" -CheckGlobal -ScriptBlock{
            $playerconfig = @{"MusicPlayerIP" = $webevent.data.MusicPlayerIP;"MusicPort" = $webevent.data.MusicPort;}
            Set-PodeState -Name "PlayerConfig" -Value $playerconfig
            ConvertTo-Json $playerconfig | Out-File "./data/config.json"
        }
        Save-PodeState -Path './data/state.json'
    }
    Write-PodeViewResponse -Path "setup" -Folder "music"
}

# Player routes. Whether the music module runs at all is set on the Modules page
# (data/modules.json), so there is no separate switch in data/server.json.
# Which Beefweb playlist each music slot plays is linked on the Player Setup page and
# saved in data/musicplaylists.json (see Music-Common.ps1). Playlists are looked up
# from Beefweb on every change, so nothing here needs Beefweb to be up at startup.
. ./module/music/Music-Common.ps1
try {
    $wzMusicSlots = @(Resolve-WZMusicSlots -Playlists (Get-WZBeefwebPlaylists))
    foreach ($s in $wzMusicSlots | Where-Object { -not $_.Id }) {
        Write-Host "Music: '$($s.Label)' has no Beefweb playlist, link one on http://$podeServer/setup"
    }
}
catch {
    Write-Host "Music: Beefweb not reachable at $(Get-WZMusicPlayerAddress), check http://$podeServer/setup"
}

Add-PodeRoute -Method get -Path "/music" -FilePath "./module/music/front/music.ps1"
Add-PodeRouteGroup -Path "/music" -Routes {
    Add-PodeRoute -Method Post -Path '/change-song' -FilePath "./module/music/api/music-changeSong.ps1"
    Add-PodeRoute -Method Post -path "/update-automation" -FilePath "./module/music/api/music-updateAutomation.ps1"
}
