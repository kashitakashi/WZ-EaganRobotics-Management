# FreeKiosk module helpers.
# Route files run in Pode runspaces that do not see functions from routes.ps1,
# so each route file dot-sources this file:  . ./module/FreeKiosk/FreeKiosk-Common.ps1
#
# Registered kiosks are kept in ./data/freekiosk.json (data/ is gitignored).
# API keys stay in that file only: they are never put in Pode state (state.json)
# and never sent back to the browser.


function Get-FKKiosks {
    if (-not (Test-Path './data/freekiosk.json')) { return @() }
    try {
        $raw = Get-Content -Path './data/freekiosk.json' -Raw
        if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
        $parsed = $raw | ConvertFrom-Json
        return @($parsed.kiosks | Where-Object { $_ })
    }
    catch {
        Write-WZLog "could not read ./data/freekiosk.json: $_" -Level Warning -Source 'FreeKiosk'
        return @()
    }
}

function Save-FKKiosks {
    param([object[]]$Kiosks)
    if (-not (Test-Path './data')) { New-Item -ItemType Directory -Path './data' | Out-Null }
    @{ kiosks = @($Kiosks) } | ConvertTo-Json -Depth 5 | Out-File -FilePath './data/freekiosk.json' -Encoding utf8 -Force
}

function Get-FKKiosk {
    param([string]$Id)
    return Get-FKKiosks | Where-Object { $_.id -eq $Id } | Select-Object -First 1
}

# What the browser is allowed to see about a kiosk (no API key).
function ConvertTo-FKPublic {
    param($Kiosk)
    return [ordered]@{
        id       = $Kiosk.id
        name     = $Kiosk.name
        host     = $Kiosk.host
        port     = [int]$Kiosk.port
        location = $Kiosk.location
        hasKey   = -not [string]::IsNullOrEmpty($Kiosk.apiKey)
        added    = $Kiosk.added
    }
}

function Test-FKId { param([string]$Id) return ($Id -match '^[a-f0-9]{8}$') }

# Hostname, IPv4 or [IPv6]; no scheme, path or port.
function Test-FKHost {
    param([string]$HostName)
    if ([string]::IsNullOrWhiteSpace($HostName)) { return $false }
    return ($HostName -match '^(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$' -or
            $HostName -match '^\[[0-9A-Fa-f:.]+\]$')
}

# Call the FreeKiosk REST API on one kiosk.
# Returns @{ ok; status; data; error } and never throws, so a dead tablet
# cannot break the page. -Raw returns the bytes (for /api/screenshot).
function Invoke-FKApi {
    param(
        [Parameter(Mandatory)] $Kiosk,
        [ValidateSet('GET', 'POST')] [string]$Method = 'GET',
        [Parameter(Mandatory)] [string]$Path,
        [hashtable]$Body,
        [int]$TimeoutSec = 5,
        [switch]$Raw
    )
    $uri = "http://$($Kiosk.host):$($Kiosk.port)$Path"
    $headers = @{}
    if (-not [string]::IsNullOrEmpty($Kiosk.apiKey)) { $headers['X-Api-Key'] = [string]$Kiosk.apiKey }

    $params = @{
        Uri                = $uri
        Method             = $Method
        Headers            = $headers
        TimeoutSec         = $TimeoutSec
        SkipHttpErrorCheck = $true
        ErrorAction        = 'Stop'
    }
    if ($Method -eq 'POST') {
        $params['ContentType'] = 'application/json'
        $params['Body'] = if ($Body) { $Body | ConvertTo-Json -Depth 5 -Compress } else { '{}' }
    }

    try {
        $resp = Invoke-WebRequest @params
    }
    catch {
        return @{ ok = $false; status = 0; data = $null; error = "Kiosk did not answer: $($_.Exception.Message)" }
    }

    $code = [int]$resp.StatusCode
    if ($Raw) {
        if ($code -ge 200 -and $code -lt 300) {
            return @{ ok = $true; status = $code; bytes = $resp.RawContentStream.ToArray(); contentType = [string]$resp.Headers['Content-Type'] }
        }
    }

    $json = $null
    $text = if ($resp.Content -is [byte[]]) { [System.Text.Encoding]::UTF8.GetString($resp.Content) } else { [string]$resp.Content }
    try { $json = $text | ConvertFrom-Json -ErrorAction Stop } catch { }

    $ok = ($code -ge 200 -and $code -lt 300) -and -not ($json -and $json.PSObject.Properties['success'] -and -not $json.success)
    $err = $null
    if (-not $ok) {
        $err = if ($code -eq 401) { 'Wrong or missing API key' }
               elseif ($json -and $json.error) { [string]$json.error }
               elseif ($code -eq 403) { 'Control commands are turned off on the kiosk' }
               else { "Kiosk answered HTTP $code" }
    }
    return @{ ok = $ok; status = $code; data = $(if ($json -and $json.PSObject.Properties['data']) { $json.data } else { $json }); error = $err }
}

function Get-FKPercent {
    param($Value)
    $n = 0
    if (-not [int]::TryParse([string]$Value, [ref]$n) -or $n -lt 0 -or $n -gt 100) {
        throw 'value must be a whole number from 0 to 100'
    }
    return $n
}

# Turn a management action from the UI into a FreeKiosk call.
# Only actions listed here can be sent, so the server is not a general proxy.
function Get-FKCommand {
    param([Parameter(Mandatory)][string]$Action, $Data)

    switch ($Action) {
        'url' {
            $url = [string]$Data.url
            if ($url -notmatch '^https?://\S+$') { throw 'url must start with http:// or https://' }
            return @{ Method = 'POST'; Path = '/api/url'; Body = @{ url = $url } }
        }
        'reload'            { return @{ Method = 'POST'; Path = '/api/reload' } }
        'wake'              { return @{ Method = 'POST'; Path = '/api/wake' } }
        'screenOn'          { return @{ Method = 'POST'; Path = '/api/screen/on' } }
        'screenOff'         { return @{ Method = 'POST'; Path = '/api/screen/off' } }
        'screensaverOn'     { return @{ Method = 'POST'; Path = '/api/screensaver/on' } }
        'screensaverOff'    { return @{ Method = 'POST'; Path = '/api/screensaver/off' } }
        'brightness'        { return @{ Method = 'POST'; Path = '/api/brightness'; Body = @{ value = (Get-FKPercent $Data.value) } } }
        'autoBrightnessOn'  { return @{ Method = 'POST'; Path = '/api/autoBrightness/enable'; Body = @{ min = 10; max = 100 } } }
        'autoBrightnessOff' { return @{ Method = 'POST'; Path = '/api/autoBrightness/disable' } }
        'volume'            { return @{ Method = 'POST'; Path = '/api/volume'; Body = @{ value = (Get-FKPercent $Data.value) } } }
        'toast' {
            $text = [string]$Data.text
            if ([string]::IsNullOrWhiteSpace($text)) { throw 'text is required' }
            return @{ Method = 'POST'; Path = '/api/toast'; Body = @{ text = $text } }
        }
        'tts' {
            $text = [string]$Data.text
            if ([string]::IsNullOrWhiteSpace($text)) { throw 'text is required' }
            return @{ Method = 'POST'; Path = '/api/tts'; Body = @{ text = $text } }
        }
        'beep'              { return @{ Method = 'POST'; Path = '/api/audio/beep' } }
        'audioStop'         { return @{ Method = 'POST'; Path = '/api/audio/stop' } }
        'clearCache'        { return @{ Method = 'POST'; Path = '/api/clearCache' } }
        'restartUi'         { return @{ Method = 'POST'; Path = '/api/restart-ui' } }
        'openSettings'      { return @{ Method = 'POST'; Path = '/api/open-settings' } }
        'lock'              { return @{ Method = 'POST'; Path = '/api/lock' } }
        'reboot'            { return @{ Method = 'POST'; Path = '/api/reboot' } }
        default             { throw "Unknown action '$Action'" }
    }
}
