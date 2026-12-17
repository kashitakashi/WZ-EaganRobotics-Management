# Music module helpers.
# Route files run in Pode runspaces that do not see functions from routes.ps1,
# so each route file dot-sources this file:  . ./module/music/Music-Common.ps1
#
# Each music slot the server plays (Walk In, Game On, ...) is linked to a Beefweb
# playlist on the Player Setup page (/setup). Links are saved in
# ./data/musicplaylists.json (gitignored) as { "playlists": { "<slot>": { "id": "p3", "title": "..." } } }.
# Beefweb playlist ids can change when foobar2000 restarts, so a link is found again by
# its saved title when the id no longer points at that title.
# A slot with no link falls back to a Beefweb playlist named exactly like the slot key.

$WZMusicMapPath = './data/musicplaylists.json'

# Slots in the order the setup page lists them. Key = the name the server uses.
$WZMusicSlots = @(
    [pscustomobject]@{ Key = 'WalkIn';      Label = 'Walk In' }
    [pscustomobject]@{ Key = 'Gamestartup'; Label = 'Game Startup' }
    [pscustomobject]@{ Key = 'TeamIntro';   Label = 'Team Intro' }
    [pscustomobject]@{ Key = 'GameOn';      Label = 'Game On (match running)' }
    [pscustomobject]@{ Key = 'Inbetween';   Label = 'In Between (after a match)' }
    [pscustomobject]@{ Key = 'CrowdRally';  Label = 'Crowd Rally' }
    [pscustomobject]@{ Key = 'Walkout';     Label = 'Walk Out' }
)

# Saved Beefweb settings from ./data/config.json (written by /setup, gitignored).
# A missing or blank IP/port falls back to local mode, localhost:8880.
# BeefwebAuth/BeefwebUser/BeefwebPassword match Beefweb's "Require authentication"
# (HTTP Basic). The password stays in that file: it is never put in Pode state
# (state.json) or sent back to the browser.
function Get-WZMusicPlayerConfig {
    $ip = 'localhost'; $port = '8880'; $saved = $false
    $auth = $false; $user = ''; $pass = ''
    if (Test-Path './data/config.json') {
        try {
            $cfg = Get-Content './data/config.json' -Raw | ConvertFrom-Json
            if (-not [string]::IsNullOrWhiteSpace($cfg.MusicPlayerIP)) { $ip = ([string]$cfg.MusicPlayerIP).Trim(); $saved = $true }
            if (-not [string]::IsNullOrWhiteSpace($cfg.MusicPort))     { $port = ([string]$cfg.MusicPort).Trim() }
            if ($null -ne $cfg.BeefwebAuth) { $auth = [bool]$cfg.BeefwebAuth }
            if ($cfg.BeefwebUser)           { $user = [string]$cfg.BeefwebUser }
            if ($cfg.BeefwebPassword)       { $pass = [string]$cfg.BeefwebPassword }
        } catch { Write-WZLog "data/config.json could not be read, using localhost:8880" -Level Warning -Source 'music' }
    }
    return [pscustomobject]@{
        MusicPlayerIP = $ip; MusicPort = $port; Saved = $saved
        BeefwebAuth = $auth; BeefwebUser = $user; BeefwebPassword = $pass
    }
}

function Save-WZMusicPlayerConfig($Config) {
    if (-not (Test-Path './data')) { New-Item -ItemType Directory -Path './data' | Out-Null }
    [ordered]@{
        MusicPlayerIP   = $Config.MusicPlayerIP
        MusicPort       = $Config.MusicPort
        BeefwebAuth     = [bool]$Config.BeefwebAuth
        BeefwebUser     = [string]$Config.BeefwebUser
        BeefwebPassword = [string]$Config.BeefwebPassword
    } | ConvertTo-Json | Set-Content -Path './data/config.json'
}

# Beefweb address as host:port.
function Get-WZMusicPlayerAddress {
    $cfg = Get-WZMusicPlayerConfig
    return "$($cfg.MusicPlayerIP):$($cfg.MusicPort)"
}

# Every call to Beefweb goes through here, so the login is sent when
# "Require authentication" is on. Same -Uri/-Method/-TimeoutSec as Invoke-RestMethod.
function Invoke-WZBeefweb {
    param([Parameter(Mandatory)][string]$Uri, [string]$Method = 'Get', [int]$TimeoutSec = 5)
    $cfg = Get-WZMusicPlayerConfig
    $headers = @{}
    if ($cfg.BeefwebAuth) {
        $token = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($cfg.BeefwebUser):$($cfg.BeefwebPassword)"))
        $headers['Authorization'] = "Basic $token"
    }
    try {
        return Invoke-RestMethod -Uri $Uri -Method $Method -Headers $headers -TimeoutSec $TimeoutSec
    }
    catch {
        $code = $null
        try { $code = [int]$_.Exception.Response.StatusCode } catch { }
        if ($code -eq 401) {
            if ($cfg.BeefwebAuth) { throw "Beefweb refused the user name or password (401). Check them on Player Setup." }
            throw "Beefweb requires a login (401). Turn on Require authentication on Player Setup and enter the user name and password."
        }
        throw
    }
}

# Playlists Beefweb has right now: id, title, itemCount. Throws if Beefweb can't be reached.
function Get-WZBeefwebPlaylists {
    param([string]$Address = (Get-WZMusicPlayerAddress))
    $res = Invoke-WZBeefweb -Uri "http://$Address/api/playlists" -TimeoutSec 5
    return @($res.playlists | ForEach-Object {
        [pscustomobject]@{ id = [string]$_.id; title = [string]$_.title; itemCount = [int]$_.itemCount }
    })
}

# Saved links as a hashtable: slot key -> @{ id; title }
function Get-WZMusicPlaylistMap {
    $map = @{}
    if (Test-Path $WZMusicMapPath) {
        try {
            $cfg = Get-Content $WZMusicMapPath -Raw | ConvertFrom-Json
            foreach ($p in @($cfg.playlists.PSObject.Properties)) {
                if ($p.Value -and ($p.Value.id -or $p.Value.title)) {
                    $map[$p.Name] = @{ id = [string]$p.Value.id; title = [string]$p.Value.title }
                }
            }
        } catch { Write-WZLog "data/musicplaylists.json could not be read, ignoring it: $_" -Level Warning -Source 'music' }
    }
    return $map
}

function Save-WZMusicPlaylistMap([hashtable]$Map) {
    if (-not (Test-Path './data')) { New-Item -ItemType Directory -Path './data' | Out-Null }
    $ordered = [ordered]@{}
    foreach ($slot in $WZMusicSlots) {
        if ($Map.ContainsKey($slot.Key)) { $ordered[$slot.Key] = [ordered]@{ id = $Map[$slot.Key].id; title = $Map[$slot.Key].title } }
    }
    @{ playlists = $ordered } | ConvertTo-Json -Depth 4 | Set-Content -Path $WZMusicMapPath
}

# For every slot: which Beefweb playlist it plays now.
# Returns objects with Key, Label, Id (Beefweb id or $null), Title, Source
# (linked / linked-by-title / name-match / missing / not-set), Saved (the saved link or $null).
function Resolve-WZMusicSlots {
    param([object[]]$Playlists, [hashtable]$Map = (Get-WZMusicPlaylistMap))
    foreach ($slot in $WZMusicSlots) {
        $saved = if ($Map.ContainsKey($slot.Key)) { $Map[$slot.Key] } else { $null }
        $hit = $null; $source = 'not-set'
        if ($saved) {
            $hit = $Playlists | Where-Object { $_.id -eq $saved.id -and (-not $saved.title -or $_.title -eq $saved.title) } | Select-Object -First 1
            if ($hit) { $source = 'linked' }
            elseif ($saved.title) {
                $hit = $Playlists | Where-Object { $_.title -eq $saved.title } | Select-Object -First 1
                $source = if ($hit) { 'linked-by-title' } else { 'missing' }
            } else { $source = 'missing' }
        } else {
            $hit = $Playlists | Where-Object { $_.title -eq $slot.Key } | Select-Object -First 1
            if ($hit) { $source = 'name-match' }
        }
        [pscustomobject]@{
            Key    = $slot.Key
            Label  = $slot.Label
            Id     = if ($hit) { $hit.id } else { $null }
            Title  = if ($hit) { $hit.title } else { $null }
            Source = $source
            Saved  = $saved
        }
    }
}

# Slot key -> Beefweb playlist id, read fresh from Beefweb, so a new link or a foobar2000
# restart needs no server restart.
function Get-WZMusicPlaylistIds {
    param([string]$Address = (Get-WZMusicPlayerAddress))
    $ids = @{}
    foreach ($s in Resolve-WZMusicSlots -Playlists (Get-WZBeefwebPlaylists -Address $Address)) {
        if ($s.Id) { $ids[$s.Key] = $s.Id }
    }
    return $ids
}
