{
    # GET /api/arena/station/:pos
    # Reports who is at one alliance station right now, using the arena
    # status and match timer that CAWebSocketClient.ps1 keeps in Pode state.

    $pos = [string]$WebEvent.Parameters['pos']
    if ($pos -notmatch '^[RB][1-3]$') {
        Write-PodeJsonResponse -StatusCode 404 -Value @{ error = 'Station must be R1, R2, R3, B1, B2 or B3' }
        return
    }
    $pos = $pos.ToUpper()

    $stateNames = @{
        0 = 'Pre-match'; 1 = 'Starting'; 2 = 'Warm-up'; 3 = 'Autonomous'; 4 = 'Pause'
        5 = 'Teleop'; 6 = 'Match complete'; 7 = 'Timeout'; 8 = 'Post-timeout'
    }

    $response = @{
        station      = $pos
        alliance     = $(if ($pos.StartsWith('R')) { 'red' } else { 'blue' })
        slot         = [int]$pos.Substring(1)
        team         = $null     # $null when no team is assigned
        robotLinked  = $false
        bypassed     = $false
        fmsConnected = $false    # false until the first arena status arrives
        matchState   = $null
        stateName    = 'No match data'
    }

    # Arena status is stored as the raw JSON string from FMS. Before the first
    # message arrives it is still the empty hashtable set in arena/init.ps1.
    Lock-PodeObject -Name 'FMSArenaStatusLock' -ScriptBlock {
        $raw = Get-PodeState -Name 'FMSArenaStatus'
        if ($raw -is [string]) {
            try { $arena = $raw | ConvertFrom-Json } catch { $arena = $null }
            $stationData = $arena.data.AllianceStations.$pos
            if ($null -ne $stationData) {
                $response.fmsConnected = $true
                $teamId = $stationData.Team.Id
                if ($teamId -and ($teamId -ne 0)) { $response.team = [int]$teamId }
                $response.robotLinked = ($stationData.DSConn.RobotLinked -eq $true)
                $response.bypassed    = ($stationData.Bypass -eq $true)
            }
        }
    }

    Lock-PodeObject -Name 'FMSArenamatchtime' -ScriptBlock {
        $rawTimer = Get-PodeState -Name 'FMSArenatimer'
        if ($rawTimer -is [string]) {
            try { $timer = $rawTimer | ConvertFrom-Json } catch { $timer = $null }
            if ($null -ne $timer.data.MatchState) {
                $state = [int]$timer.data.MatchState
                $response.matchState = $state
                $response.stateName  = $(if ($stateNames.ContainsKey($state)) { $stateNames[$state] } else { 'Unknown' })
            }
        }
    }

    Add-PodeHeader -Name 'Cache-Control' -Value 'no-store'
    Write-PodeJsonResponse -Value $response
}
