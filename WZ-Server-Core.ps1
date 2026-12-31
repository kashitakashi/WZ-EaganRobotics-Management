{
    # Writes a message to the terminal and to ./log/server_<date>.log, where the Server Logs
    # page (/system/logs) shows it. Defined here, not in WZ-Logging.ps1, because Pode makes
    # functions from this file available in every route, timer and logging runspace.
    #   Write-WZLog "Beefweb not reachable" -Level Warning -Source music
    function Write-WZLog {
        param(
            [Parameter(Mandatory, Position = 0)] [AllowEmptyString()] [string] $Message,
            [ValidateSet('Debug', 'Info', 'Warning', 'Error')] [string] $Level = 'Info',
            [string] $Source = 'server',
            [string] $Detail = '',
            [ValidateSet('server', 'errors', 'requests')] [string] $Log = 'server',
            [datetime] $Date = [datetime]::Now,
            [switch] $NoTerminal
        )
        if (-not $NoTerminal) {
            $label = if ($Source -and $Source -ne 'server') { "$($Source): $Message" } else { $Message }
            Write-Host ('[{0:MM/dd/yy} {0:HH:mm:ss}] [{1}] {2}' -f $Date, $Level, $label)
            if ($Detail) { Write-Host $Detail }
        }
        try {
            $line = ([ordered]@{
                t = $Date.ToString('yyyy-MM-ddTHH:mm:ss.fffzzz'); lvl = $Level; log = $Log
                src = $Source; msg = $Message; detail = $Detail
            } | ConvertTo-Json -Compress) + "`n"
            $file = './log/{0}_{1:yyyy-MM-dd}.log' -f $Log, $Date
            Enter-PodeLockable -Name 'WZLogLock' -Timeout 2000
            try { [System.IO.File]::AppendAllText($file, $line) }
            finally { Exit-PodeLockable -Name 'WZLogLock' }
        } catch { }
    }

    # Background work that must not hold up the FMS client. Start-WZWork runs the Pode task
    # $Name, or tells the copy that is already running to go round once more. The task loops on
    # Test-WZWork, so any number of requests while it is busy become one more pass.
    function Start-WZWork([string] $Name) {
        Enter-PodeLockable -Name 'WZWorkLock'
        try {
            $work = Get-PodeState -Name 'WZWork'
            $work["$Name.wanted"] = $true
            if ($work["$Name.running"]) { return }
            $work["$Name.running"] = $true
            try { Invoke-PodeTask -Name $Name | Out-Null }
            catch {
                $work["$Name.running"] = $false
                Write-WZLog "Task $Name did not start: $($_.Exception.Message)" -Level Error
            }
        } finally { Exit-PodeLockable -Name 'WZWorkLock' }
    }
    function Test-WZWork([string] $Name) {
        Enter-PodeLockable -Name 'WZWorkLock'
        try {
            $work = Get-PodeState -Name 'WZWork'
            $go = [bool]$work["$Name.wanted"]
            $work["$Name.wanted"] = $false
            if (-not $go) { $work["$Name.running"] = $false }
            return $go
        } finally { Exit-PodeLockable -Name 'WZWorkLock' }
    }

    # attach to port 80 for http, and port 443 for https
    # data/server.json is read again here, not only in server.ps1, so a reload in place
    # (Restart on /system without start-server.ps1) uses what the Server Config page saved.
    try {
        $serverSettings = Get-Content -Path "./data/server.json" -Raw | ConvertFrom-Json -ErrorAction Stop
        $podeServer = $serverSettings.server
        $FMSAddress = $serverSettings.FMS
    } catch { Write-Host "data/server.json could not be read again, keeping the settings from startup: $_" }
    Add-PodeEndpoint -Address $podeServer -Port 80 -Protocol Http
    Add-PodeEndpoint -Address $podeServer -Port 80 -Protocol Ws
    # A certificate problem must not keep the server down, so without one it stays on HTTP.
    $wzHttps = $null
    $wzHttpsError = ''
    if ($serverSettings.https -eq $true) {
        try {
            . ./WZ-Https.ps1
            $wzHttps = Get-WZCertificate $podeServer
            Add-PodeEndpoint -Address $podeServer -Port 443 -Protocol Https -X509Certificate $wzHttps.Certificate
            Add-PodeEndpoint -Address $podeServer -Port 443 -Protocol Wss -X509Certificate $wzHttps.Certificate
        } catch {
            $wzHttps = $null
            $wzHttpsError = $_.Exception.Message
        }
    }

    Set-PodeViewEngine -Type Pode
    # Logging: Pode's error log, server messages (Write-WZLog below) and web requests go to
    # ./log as JSON lines, shown on /system/logs. See WZ-Logging.ps1.
    . ./WZ-Logging.ps1
    Initialize-WZLogging
    if ($wzHttpsError) { Write-WZLog "HTTPS is off, the certificate could not be used: $wzHttpsError" -Level Error -Source 'https' }
    if ($wzHttps) {
        if ($wzHttps.Created) { Write-WZLog 'New self-signed certificate made in data/https' -Source 'https' }
        if ($wzHttps.Missing) {
            Write-WZLog "The certificate does not cover $($wzHttps.Missing -join ', '). To make a new one, delete data/https and restart." -Level Warning -Source 'https'
        }
        # Send HTTP to HTTPS. 307 keeps the method and body, and browsers do not remember it,
        # so turning HTTPS off again works.
        Add-PodeMiddleware -Name 'WZHttpsRedirect' -ScriptBlock {
            if ($WebEvent.Endpoint.Protocol -ne 'http') { return $true }
            foreach ($p in $using:WZHttpPaths) {
                if ($WebEvent.Path -eq $p -or $WebEvent.Path.StartsWith("$p/", [StringComparison]::OrdinalIgnoreCase)) { return $true }
            }
            # This server calls its own API over HTTP, e.g. to change the music when a match starts.
            $handler = $WebEvent.Request.Handler
            if ($WebEvent.Method -notin @('get', 'head') -and
                $handler.RemoteEndPoint.Address.Equals($handler.LocalEndPoint.Address)) { return $true }
            # FreeKiosk tablets cannot open a page with a self-signed certificate.
            if (Test-Path './data/freekiosk.json') {
                $from = $handler.RemoteEndPoint.Address
                if ($from.IsIPv4MappedToIPv6) { $from = $from.MapToIPv4() }
                try { $kiosks = (Get-Content './data/freekiosk.json' -Raw | ConvertFrom-Json).kiosks } catch { $kiosks = @() }
                foreach ($k in $kiosks) { if (([string]$k.host).Trim('[', ']') -eq $from.ToString()) { return $true } }
            }
            $url = $WebEvent.Request.Url
            Set-PodeHeader -Name 'Location' -Value "https://$($url.Host)$($url.PathAndQuery)"
            Set-PodeResponseStatus -Code 307 -NoErrorPage
            return $false
        }
    }
    Write-Debug "init Pode State and Lock Tables"
    #init the podestate and lock table
    # A state file that cannot be read is moved aside: it must never keep the server from starting
    try { Restore-PodeState -Path "./data/state.json" }
    catch {
        $wzBadState = "./data/state.bad-$(Get-Date -Format 'yyyyMMdd-HHmmss').json"
        Write-WZLog "data/state.json could not be read, starting without it (moved to $wzBadState): $($_.Exception.Message)" -Level Error
        Move-Item -Path "./data/state.json" -Destination $wzBadState -Force -ErrorAction SilentlyContinue
    }
    New-PodeLockable -Name 'WZWorkLock'
    Set-PodeState -Name 'WZWork' -Value @{} | Out-Null   # never keep what state.json says is running


    set-podestate -Name "Nexuslink" |Out-Null
    

    New-PodeLockable -name "NexusLock"

    # ------------------------------------------------------------------
    # Module auto-loader
    # Every folder in ./module is a module. For each one:
    #   init.ps1    (optional) - Pode state / lockables, dot-sourced first
    #   routes.ps1  (optional) - Add-PodeRoute calls, dot-sourced second
    #   module.json (optional) - { "enabled": true, "order": 100 }
    # All inits run before any routes, so routes can use another module's state.
    # Modules load by "order" (low first, default 100), then by folder name.
    # To skip a module without deleting it, set "enabled": false in its module.json,
    # list it in "disabledModules" in ./data/server.json, or turn it off on the
    # Modules page (/system/modules), which writes ./data/modules.json.
    # The rules live in WZ-Modules.ps1, shared with the Modules page.
    # ------------------------------------------------------------------
    . ./WZ-Modules.ps1
    $wzModules = @(Get-WZModuleList)

    foreach ($wzMod in $wzModules | Where-Object { -not $_.Enabled }) {
        Write-WZLog "Module '$($wzMod.Name)' disabled, skipping" -Source 'modules'
    }
    $wzModules = @($wzModules | Where-Object Enabled)
    # Names of the modules that loaded, so other modules can check, e.g. the FMS client
    # only switches music when the music module is on.
    Set-PodeState -Name 'WZLoadedModules' -Value @($wzModules.Name) | Out-Null

    # Each loaded module's menu/ folder holds its pages (Pode view folder named after the
    # module) and menu.json, its links in the top menu and on the home page. The menu is
    # built once here, so a module that is off has no pages and no links.
    foreach ($wzMod in $wzModules) {
        $wzMenuDir = Join-Path $wzMod.Path 'menu'
        if (Test-Path $wzMenuDir -PathType Container) {
            try { Add-PodeViewFolder -Name $wzMod.Name -Source $wzMenuDir }
            catch { Write-WZLog "Module '$($wzMod.Name)': menu folder not added: $_" -Level Warning -Source 'modules' }
        }
    }
    $wzMenuItems = @(Get-WZMenuItems $wzModules)
    Set-PodeState -Name 'WZNavHtml' -Value (ConvertTo-WZNavHtml $wzMenuItems) | Out-Null
    Set-PodeState -Name 'WZHomeHtml' -Value (ConvertTo-WZHomeHtml $wzMenuItems) | Out-Null

    # Pass 1: state and lock tables
    foreach ($wzMod in $wzModules) {
        $wzFile = Join-Path $wzMod.Path 'init.ps1'
        if (Test-Path $wzFile) {
            Write-Debug "[$($wzMod.Name)] loading init.ps1"
            try { . $wzFile }
            catch { Write-WZLog "Module '$($wzMod.Name)' init.ps1 failed: $_" -Level Error -Source 'modules' -Detail $_.ScriptStackTrace }
        }
    }

    # Pass 2: routes
    foreach ($wzMod in $wzModules) {
        $wzFile = Join-Path $wzMod.Path 'routes.ps1'
        if (Test-Path $wzFile) {
            Write-Debug "[$($wzMod.Name)] loading routes.ps1"
            try { . $wzFile }
            catch { Write-WZLog "Module '$($wzMod.Name)' routes.ps1 failed: $_" -Level Error -Source 'modules' -Detail $_.ScriptStackTrace }
        }
    }

    Write-WZLog "Server starting on $($podeServer):80$(if ($wzHttps) { ' and :443 (HTTPS)' }), Pode $((Get-Module Pode).Version), modules: $(@($wzModules.Name) -join ', ')" -Source 'server'

    $WSURL = "ws://" + $FMSAddress +":8080/match_play/websocket"
    if($serverSettings.FMSConnect){
        Write-Debug "Starting WebSocket"
        # A reload in place keeps Pode's closed WebSocket client from before, which can never
        # connect again, so start with a new one
        $PodeContext.Server.WebSockets.Consumer = $null
        $PodeContext.Server.WebSockets.Connections = @{}
        # One thread, so messages are handled in the order the FMS sent them.
        # Set-PodeWebSocketConcurrency -Maximum 1 would still start two.
        $PodeContext.Threads.WebSockets = 1
        # The slow parts of that work, started with Start-WZWork. Enough threads for each to wait on its own device.
        Set-PodeTaskConcurrency -Maximum 4
        Add-PodeTask -Name 'WZStationLights' -FilePath "./module/Game2026/tasks/StationLights.ps1"
        Add-PodeTask -Name 'WZHubLights' -FilePath "./module/Game2026/tasks/HubLights.ps1"
        Add-PodeTask -Name 'WZMusicChange' -FilePath "./module/Game2026/tasks/MusicChange.ps1"
        try {Connect-PodeWebSocket -Url $WSURL -Name "CA" -FilePath "./module/Game2026/routes/CAWebSocketClient.ps1"}
        catch {Write-WZLog "Websocket to FMS Software failed, trying again every 5 seconds: $($_.Exception.Message)" -Level Error -Source 'fms'}
        # Connect again whenever the FMS restarts, or was not running yet when this server started
        Add-PodeTimer -Name 'WZFmsReconnect' -Interval 5 -ArgumentList $WSURL -ScriptBlock {
            param($url)
            # Pode has no public way to ask whether a WebSocket is still open
            $socket = $PodeContext.Server.WebSockets.Consumer.GetWebSocket('CA')
            if ($socket.IsConnected) { return }
            $uri = [uri]$url
            $tcp = [System.Net.Sockets.TcpClient]::new()
            try { if (-not $tcp.ConnectAsync($uri.Host, $uri.Port).Wait(2000)) { return } }   # still down
            catch { return }
            finally { $tcp.Dispose() }
            try {
                if (Test-PodeWebSocket -Name 'CA') { Remove-PodeWebSocket -Name 'CA' }
                Connect-PodeWebSocket -Url $url -Name 'CA' -FilePath './module/Game2026/routes/CAWebSocketClient.ps1'
                Write-WZLog "Connected to the FMS at $($uri.Host)" -Source 'fms'
            }
            catch { Write-WZLog "The FMS at $($uri.Host) refused the connection: $($_.Exception.Message)" -Level Warning -Source 'fms' }
        }
    }else{write-debug "Setting for Websocket is disabled skipping WS connection"}

    Add-PodeRoute -Method get -Path "/" -ScriptBlock{Write-PodeViewResponse -Path "index"}
    # Nexus settings page. Saves data/Nexus.json in the shape "WZNexus Link.ps1" reads.
    Add-PodeRoute -Method Get,Post -Path "/nexus" -ScriptBlock {
        $path = './data/Nexus.json'
        $message = ''
        $failed = $false
        $saved = $null
        Enter-PodeLockable -Name 'NexusLock'
        try {
            if (Test-Path -Path $path) {
                try { $saved = Get-Content -Path $path -Raw | ConvertFrom-Json -ErrorAction Stop }
                catch { $failed = $true; $message = 'data/Nexus.json could not be read. Enter both keys to replace it.' }
            }
            $eventKey = [string]$saved.eventid
            if ($WebEvent.Method -eq 'post') {
                $failed = $true
                $eventKey = ([string]$WebEvent.Data.EventKey).Trim()
                $apiKey = ([string]$WebEvent.Data.APIKEY).Trim()
                if (-not $apiKey) { $apiKey = [string]$saved.API }   # blank keeps the saved key
                if (-not $apiKey) { $message = 'Not saved. API Key is required.' }
                elseif ($eventKey -notmatch '^[A-Za-z0-9_-]+$') { $message = 'Not saved. Event Key must be letters and numbers, like 2026mnwz.' }
                else {
                    $new = [pscustomobject]@{ eventid = $eventKey; API = $apiKey }
                    $new | ConvertTo-Json | Set-Content -Path $path -ErrorAction Stop
                    $saved = $new
                    $failed = $false
                    $message = 'Saved.'
                }
            }
        }
        catch {
            Write-WZLog "Nexus settings not saved: $($_.Exception.Message)" -Level Error -Source 'nexus'
            $failed = $true
            $message = "Not saved. $($_.Exception.Message)"
        }
        finally { Exit-PodeLockable -Name 'NexusLock' }
        # the API key itself is never sent to the browser
        Write-PodeViewResponse -Path "Nexusconfig" -Data @{
            EventKey     = [System.Net.WebUtility]::HtmlEncode($eventKey)
            KeyHint      = if ($saved.API) { 'Saved. Leave blank to keep it' } else { '' }
            Message      = [System.Net.WebUtility]::HtmlEncode($message)
            MessageClass = if ($failed) { 'error' } else { 'ok' }
        }
    }
    Add-PodeRouteGroup -path "/pode" -Routes{
                Add-PodeRoute -Method Get -Path "/update" -ScriptBlock {
            $response = (git pull)
            Write-PodeTextResponse $response
        }
        Add-PodeRoute -Method Get -Path "/save" -ScriptBlock {
            if(!(Test-Path ./data/)){
                mkdir ./data
            }
            Lock-PodeObject -ScriptBlock {
                Save-PodeState -Path './data/state.json'
            }
        }
        add-poderoute -Method get -path "/reload" -ScriptBlock{
            if(!(Test-Path ./data/)){
                mkdir ./data
            }
            Lock-PodeObject -ScriptBlock {
                Save-PodeState -Path './data/state.json'
            } 
            
            if($serverSettings.FMSConnect){Disconnect-PodeWebSocket -name "CA"}
            restart-podeServer
        }
        add-poderoute -Method get -path "/reset" -ScriptBlock{
            if((Test-Path ./data/)){
                Remove-Item "./data/state.json"
            }
            Disconnect-PodeWebSocket -name "CA"
            restart-podeServer
        }
    }
}