{
    # GET  /api/music/playlists  -> Beefweb playlists + what each music slot is linked to
    # POST /api/music/playlists  { "playlists": { "<slot>": "<beefweb id>" or "" } } saves the links
    . ./module/music/Music-Common.ps1
    $address = Get-WZMusicPlayerAddress
    $playlists = @()
    $err = $null
    try { $playlists = @(Get-WZBeefwebPlaylists -Address $address) }
    catch { $err = "Could not reach Beefweb at $address : $($_.Exception.Message)" }

    if ($WebEvent.Method -eq 'post') {
        if ($err) {
            Write-PodeJsonResponse -StatusCode 502 -Value @{ success = $false; error = $err }
            return
        }
        $map = Get-WZMusicPlaylistMap
        $sent = $WebEvent.Data.playlists
        foreach ($slot in $WZMusicSlots) {
            if ($null -eq $sent) { break }
            $val = if ($sent -is [System.Collections.IDictionary]) { $sent[$slot.Key] } else { $sent.($slot.Key) }
            if ($null -eq $val) { continue }          # slot not sent: keep what was saved
            $id = [string]$val
            if ([string]::IsNullOrWhiteSpace($id)) { $map.Remove($slot.Key); continue }
            $pl = $playlists | Where-Object { $_.id -eq $id } | Select-Object -First 1
            if (-not $pl) {
                Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = "Beefweb has no playlist with id $id (for $($slot.Label)). Refresh and try again." }
                return
            }
            $map[$slot.Key] = @{ id = $pl.id; title = $pl.title }
        }
        Save-WZMusicPlaylistMap $map
    }

    $slots = @(Resolve-WZMusicSlots -Playlists $playlists | ForEach-Object {
        @{
            key = $_.Key; label = $_.Label; id = $_.Id; title = $_.Title; source = $_.Source
            savedTitle = if ($_.Saved) { $_.Saved.title } else { $null }
        }
    })
    Write-PodeJsonResponse -Depth 5 -Value @{
        success   = $true
        address   = $address
        connected = (-not $err)
        error     = $err
        playlists = $playlists
        slots     = $slots
    }
}
