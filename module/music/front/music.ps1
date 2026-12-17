{
    . ./module/music/Music-Common.ps1
    $apiIPPort = Get-WZMusicPlayerAddress
    $items = @()
    try {
        $rallyid = (Get-WZMusicPlaylistIds -Address $apiIPPort).CrowdRally
        if ($rallyid) {
            $playlist = Invoke-WZBeefweb -Uri "http://$apiIPPort/api/playlists/$rallyid/items/0%3A100?columns=%25title%25,%25artist%25,%25album%25"
            $items = $playlist.playlistItems.items
        }
    }
    catch { Write-WZLog "crowd rally list not loaded: $($_.Exception.Message)" -Level Warning -Source 'music' }
    Write-PodeViewResponse -Path "MusicControl" -Folder "music" -Data @{"payload" = $items;}
}
