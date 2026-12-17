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

    # attach to port 80 for http
    # data/server.json is read again here, not only in server.ps1, so a reload in place
    # (Restart on /system without start-server.ps1) uses what the Server Config page saved.
    try {
        $serverSettings = Get-Content -Path "./data/server.json" -Raw | ConvertFrom-Json -ErrorAction Stop
        $podeServer = $serverSettings.server
        $FMSAddress = $serverSettings.FMS
    } catch { Write-Host "data/server.json could not be read again, keeping the settings from startup: $_" }
    Add-PodeEndpoint -Address $podeServer -Port 80 -Protocol Http
    Add-PodeEndpoint -Address $podeServer -Port 80 -Protocol Ws

    Set-PodeViewEngine -Type Pode
    # Logging: Pode's error log, server messages (Write-WZLog below) and web requests go to
    # ./log as JSON lines, shown on /system/logs. See WZ-Logging.ps1.
    . ./WZ-Logging.ps1
    Initialize-WZLogging
    Write-Debug "init Pode State and Lock Tables"
    #init the podestate and lock table
    Restore-PodeState -Path "./data/state.json"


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

    Write-WZLog "Server starting on $($podeServer):80, Pode $((Get-Module Pode).Version), modules: $(@($wzModules.Name) -join ', ')" -Source 'server'

    $WSURL = "ws://" + $FMSAddress +":8080/match_play/websocket"
    if($serverSettings.FMSConnect){
        Write-Debug "Starting WebSocket"
        try {Connect-PodeWebSocket -Url $WSURL -Name "CA" -FilePath "./module/Game2026/routes/CAWebSocketClient.ps1"}
        catch {Write-WZLog "Websocket to FMS Software failed check connection and reset server if FMS is up: $($_.Exception.Message)" -Level Error -Source 'fms'}
    }else{write-debug "Setting for Websocket is disabled skipping WS connection"}

    Add-PodeRoute -Method get -Path "/" -ScriptBlock{Write-PodeViewResponse -Path "index"}
    Add-PodeRoute -Method get -Path "/nexus" -ScriptBlock {Write-PodeViewResponse -Path "Nexusconfig"}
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