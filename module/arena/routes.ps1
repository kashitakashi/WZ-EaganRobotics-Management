# Arena module routes - loaded automatically by WZ-Server-Core.ps1

# Pages
Add-PodeRouteGroup -Path "/arena" -Routes {
    Add-PodeRoute -Method Get -Path "/scorekeeper" -ScriptBlock {Write-PodeViewResponse -Path "Scorekeeper" -Folder "arena"}
    Add-PodeRoute -Method Get -Path "/Announcer" -ScriptBlock {Write-PodeViewResponse -Path "AnnouncerDisplay" -Folder "arena"}
    Add-PodeRoute -method get -Path "/points" -ScriptBlock{Write-PodeViewResponse -Path "ScoreDashboard" -Folder "arena"}
    Add-PodeRoute -method get -Path "/final" -ScriptBlock{Write-PodeViewResponse -Path "FullscreenDisplay" -Folder "arena"}
    add-poderoute -Method Get -Path "/Test" -ScriptBlock {Write-PodeViewResponse -Path "testArena" -Folder "arena"}
    Add-PodeRouteGroup -Path "/Audiance" -Routes {
        Add-PodeRoute -Path "/game" -Method Get -ScriptBlock {Write-PodeViewResponse -Path "AudianceGameBug" -Folder "arena"}
        Add-PodeRoute -Path "/AudioPlayback" -Method Get -ScriptBlock {Write-PodeViewResponse -Path "soundplayer" -Folder "arena"}
    }
    Add-PodeRoute -Method get -Path "/stack" -ScriptBlock {Write-PodeViewResponse -Path "stacklightTest" -Folder "arena"}
    Add-PodeRoute -Method Get,Post -Path "/rules" -FilePath "./module/arena/api/Rules-Add.ps1"
    Add-PodeRoute -Method get -Path "/wstest" -ScriptBlock {Write-PodeViewResponse -Path "WSTestCode" -Folder "arena"}

    Add-PodeRoute -Method get -Path "/log" -scriptblock {Write-PodeDirectoryResponse -Path "./log"}
    add-podeRoute -method get -Path "/log/:filename" -ScriptBlock{
        #a plain file name only: %2F in the address would otherwise reach files outside log/, such as the keys in data/
        $filename = [string]$WebEvent.Parameters['filename']
        if ($filename -notmatch '^[A-Za-z0-9_-][A-Za-z0-9_.-]*$') { Set-PodeResponseStatus -Code 404; return }
        $filepath = "./log/"+$filename
        Write-PodejsonResponse -path $filepath
    }
}

# API
Add-PodeRoute -Method Get,Post -Path "/api/arena" -ContentType 'application/json' -FilePath "./module/arena/api/arena.ps1"
Add-PodeRouteGroup -Path "/api/arena" -Routes {
    Add-PodeRoute -Method get,Post -path "/test" -FilePath "./module/arena/api/Test-Arena.ps1"
    Add-PodeRouteGroup -Path "/test" -Routes{
        Add-PodeRoute -Method Post -Path "/playSound" -ScriptBlock {
            $fileselection = $webevent.data.sound
            Send-PodeSignal -Value @{"type"="playaudio";"data"=$fileselection}
        }
    }
    Add-PodeRoute -Method get -Path "/points" -FilePath "./module/arena/api/Arenapoints.ps1"
    add-poderoute -Method get,post -Path "/state" -ContentType 'application/json' -FilePath "./module/arena/api/ArenaStateChange.ps1"
    Add-PodeRoute -Method get,post -Path "/bypass/:pos" -FilePath "./module/arena/api/FMS-Bypass.ps1"
    add-poderoute -Method Get -Path "/team/:pos" -FilePath "./module/arena/api/FMS-TeamList.ps1"
    Add-PodeRoute -Method Get -Path "/matchstart" -ScriptBlock {Send-PodeWebSocket -name "CA" -Message @{"type"="startMatch";"data"=@{"muteMatchSounds"=$false}}}
    Add-PodeRoute -Method Get -Path "/abortmatch" -ScriptBlock {Send-PodeWebSocket -name "CA" -Message @{"type"="abortMatch"}}
    Add-PodeRoute -Method Get -Path "/AudianceDisplay" -FilePath "./module/arena/api/AudianceDisplay.ps1"
    Add-PodeRoute -Method Get -Path "/FullScreenDisplay" -FilePath "./module/arena/api/AudianceDisplayFull.ps1"
}
