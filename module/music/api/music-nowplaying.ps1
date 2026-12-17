{
    # GET /api/music/nowplaying -> what foobar2000 (Beefweb) is playing right now:
    # playback state, playlist (and which music slot it is linked to), song, position.
    . ./module/music/Music-Common.ps1
    $address = Get-WZMusicPlayerAddress
    try {
        $q = Invoke-WZBeefweb -TimeoutSec 3 -Uri "http://$address/api/query?player=true&playlists=true&trcolumns=%25title%25,%25artist%25,%25album%25"
    }
    catch {
        Write-PodeJsonResponse -Value @{ connected = $false; address = $address; error = "Beefweb at ${address}: $($_.Exception.Message)" }
        return
    }
    $player = $q.player
    $item = $player.activeItem
    $playlists = @($q.playlists | ForEach-Object { [pscustomobject]@{ id = [string]$_.id; title = [string]$_.title; itemCount = [int]$_.itemCount } })
    $pl = $playlists | Where-Object { $_.id -eq $item.playlistId } | Select-Object -First 1

    # Which music slots play from this playlist (a playlist can be picked for more than one)
    $slots = @()
    if ($pl) {
        $slots = @(Resolve-WZMusicSlots -Playlists $playlists | Where-Object { $_.Id -eq $pl.id } | ForEach-Object { $_.Label -replace '\s*\(.*\)$', '' })
    }
    $cols = @($item.columns)
    $current = Get-PodeState -Name 'currentlyplaying'
    Write-PodeJsonResponse -Depth 5 -Value @{
        connected     = $true
        address       = $address
        state         = [string]$player.playbackState      # playing / paused / stopped
        playlistId    = if ($pl) { $pl.id } else { $null }
        playlistTitle = if ($pl) { $pl.title } else { $null }
        slots         = $slots
        index         = $item.index
        title         = if ($cols.Count -ge 1) { $cols[0] } else { $null }
        artist        = if ($cols.Count -ge 2) { $cols[1] } else { $null }
        album         = if ($cols.Count -ge 3) { $cols[2] } else { $null }
        position      = [double]$item.position
        duration      = [double]$item.duration
        lastButton    = if ($current) { $current.Player } else { $null }
    }
}
