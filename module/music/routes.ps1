# Music module routes - loaded automatically by WZ-Server-Core.ps1
# Runs inside the Pode server scriptblock, so $serverSettings / $podeServer are available.

Add-PodeRouteGroup -Path '/api' -Routes {
    Add-PodeRoute -Method get -Path "/Music" -ScriptBlock {
        Lock-PodeObject -Name "currentlyplayingLock" -CheckGlobal -ScriptBlock{
            $payload = Get-PodeState -Name "currentlyplaying"
            Write-PodeJsonResponse -Value $payload
        }
    }
    Add-PodeRoute -Method get -Path "/Music/automation" -ScriptBlock {
        Lock-PodeObject -Name "PlayerAutomationLock" -CheckGlobal -ScriptBlock{
            $payload = Get-PodeState -Name "AutomationStatus"
            Write-PodeJsonResponse -Value $payload
        }
    }
}

if($serverSettings.Music){
    if (Test-Path -Path "./data/config.json") {
        $playerconfig = Get-Content -Path "./data/config.json" -ErrorAction SilentlyContinue | ConvertFrom-Json
        $MPIP = $playerconfig.MusicPlayerIP
        $musicPort = $playerconfig.MusicPort
        $MusicPlayerIP= $MPIP+":"+$musicPort
    }
    else {
        #assume players is in local mode
        $MPIP = "localhost"
        $musicPort = "8880"
        $MusicPlayerIP= $MPIP+":"+$musicPort
    }
    try {
        $playlistIDs =Invoke-RestMethod -Uri "http://$MusicPlayerIP/api/playlists/"
        Write-podehost "got Playlist"
    }
    catch {
        Write-Podehost "Error with playlist capture navigate to http://$podeserver/setup to setup player"
        Add-PodeRoute -Method Post,get -Path '/setup' -ScriptBlock {
            if ($webevent.method -eq "post") {
                Lock-PodeObject -Name "PlayerConfigLock" -CheckGlobal -ScriptBlock{
                    $playerconfig = @{"MusicPlayerIP" = $webevent.data.MusicPlayerIP;"MusicPort" = $webevent.data.MusicPort; "DJIP" = $webevent.data.DJIP;}
                    Set-PodeState -Name "PlayerConfig" -Value $playerconfig
                    ConvertTo-Json $playerconfig | Out-File "./data/config.json"
                }
                Save-PodeState -Path './data/state.json'
            }
            Write-PodeViewResponse -Path "setup"
        }
    }
    $PlayerIndex = @{}
    foreach ($player in $playlistIDs.playlists){
        $PlayerIndex.Add($player.title,$player.id)
    }
    Lock-PodeObject -Name "playlistlock" -ScriptBlock {
        Set-PodeState -Name "PlaylistConfig" -Value $PlayerIndex
    }

    Write-podehost "indexed Playlist"
    Add-PodeRoute -Method get -Path "/music" -FilePath "./module/music/front/music.ps1"
    Add-PodeRouteGroup -Path "/music" -Routes {
        Add-PodeRoute -Method Post -Path '/change-song' -FilePath "./module/music/api/music-changeSong.ps1"
        Add-PodeRoute -Method Post -path "/update-automation" -FilePath "./module/music/api/music-updateAutomation.ps1"
    }
}
