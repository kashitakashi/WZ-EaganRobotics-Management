{
    # attach to port 80 for http
    Add-PodeEndpoint -Address $podeServer -Port 80 -Protocol Http
    Add-PodeEndpoint -Address $podeServer -Port 80 -Protocol Ws

    Set-PodeViewEngine -Type Pode
    New-PodeLoggingMethod -Terminal | Enable-PodeErrorLogging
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
    # To skip a module without deleting it, set "enabled": false in its module.json
    # or list it in "disabledModules" in ./data/server.json.
    # ------------------------------------------------------------------
    $wzDisabled = @($serverSettings.disabledModules)
    $wzModules = Get-ChildItem -Path "./module" -Directory | ForEach-Object {
        $wzDir = $_
        $wzEnabled = $true
        $wzOrder = 100
        $wzCfgPath = Join-Path $wzDir.FullName 'module.json'
        if (Test-Path $wzCfgPath) {
            try {
                $wzCfg = Get-Content $wzCfgPath -Raw | ConvertFrom-Json
                if ($null -ne $wzCfg.enabled) { $wzEnabled = [bool]$wzCfg.enabled }
                if ($null -ne $wzCfg.order)   { $wzOrder   = [int]$wzCfg.order }
            } catch { Write-Host "Module '$($wzDir.Name)': bad module.json, using defaults" }
        }
        if ($wzDisabled -contains $wzDir.Name) { $wzEnabled = $false }
        [pscustomobject]@{ Name = $wzDir.Name; Path = $wzDir.FullName; Enabled = $wzEnabled; Order = $wzOrder }
    } | Sort-Object Order, Name

    foreach ($wzMod in $wzModules | Where-Object { -not $_.Enabled }) {
        Write-Host "Module '$($wzMod.Name)' disabled, skipping"
    }
    $wzModules = @($wzModules | Where-Object Enabled)

    # Pass 1: state and lock tables
    foreach ($wzMod in $wzModules) {
        $wzFile = Join-Path $wzMod.Path 'init.ps1'
        if (Test-Path $wzFile) {
            Write-Debug "[$($wzMod.Name)] loading init.ps1"
            try { . $wzFile }
            catch { Write-Host "Module '$($wzMod.Name)' init.ps1 failed: $_" }
        }
    }

    # Pass 2: routes
    foreach ($wzMod in $wzModules) {
        $wzFile = Join-Path $wzMod.Path 'routes.ps1'
        if (Test-Path $wzFile) {
            Write-Debug "[$($wzMod.Name)] loading routes.ps1"
            try { . $wzFile }
            catch { Write-Host "Module '$($wzMod.Name)' routes.ps1 failed: $_" }
        }
    }

    $WSURL = "ws://" + $FMSAddress +":8080/match_play/websocket"
    if($serverSettings.FMSConnect){
        Write-Debug "Starting WebSocket"
        try {Connect-PodeWebSocket -Url $WSURL -Name "CA" -FilePath "./module/Game2026/routes/CAWebSocketClient.ps1"}
        catch {Write-Host "Websocket to FMS Software failed check connection and reset server if FMS is up"}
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