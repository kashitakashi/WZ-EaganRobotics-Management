# StationDisplay module routes - loaded automatically by WZ-Server-Core.ps1
#
#   Display page : /arena/station/R1 ... /arena/station/B3   (add ?small=1 for number only)
#   Data (JSON)  : /api/arena/station/:pos
#
# Needs the arena module: the API reads its FMSArenaStatus / FMSArenatimer state and
# its FMSArenaStatusLock / FMSArenamatchtime locks. All inits run before any routes,
# so those exist by the time a request arrives.
# $serverSettings is available here because routes.ps1 runs inside the server scriptblock.

if (@($serverSettings.disabledModules) -contains 'arena') {
    Write-WZLog "the arena module is disabled on this machine, so station displays will show no team data" -Level Warning -Source 'StationDisplay'
}

Add-PodeRoute -Method Get -Path '/arena/station/:pos' -ScriptBlock {
    $pos = [string]$WebEvent.Parameters['pos']

    # Only R1-R3 / B1-B3 are allowed. This also keeps the value safe to
    # place inside the page, since it is the only thing the view prints.
    if ($pos -notmatch '^[RB][1-3]$') {
        Set-PodeResponseStatus -Code 404 -Description 'Station must be R1, R2, R3, B1, B2 or B3'
        return
    }

    $pos      = $pos.ToUpper()
    $alliance = if ($pos.StartsWith('R')) { 'red' } else { 'blue' }
    $slot     = $pos.Substring(1)
    $label    = if ($pos.StartsWith('R')) { "Red $slot" } else { "Blue $slot" }

    Write-PodeViewResponse -Path 'StationDisplay' -Folder 'StationDisplay' -Data @{
        pos      = $pos
        alliance = $alliance
        slot     = $slot
        label    = $label
    }
}

Add-PodeRouteGroup -Path '/api/arena' -Routes {
    Add-PodeRoute -Method Get -Path '/station/:pos' -FilePath './module/StationDisplay/api/StationDisplay.ps1'
}
