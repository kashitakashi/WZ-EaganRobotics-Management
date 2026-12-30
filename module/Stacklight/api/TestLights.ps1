{
    # POST /api/arena/Stack/test  { "stack": "blue|red|center", "relay": 1-8, "state": "on|blink|off" }
    # Sets one relay on a stack light controller, for the Stack Lights page (/arena/stack).
    # The controller API is POST http://<address>[:<port>]/set/<relay>/<state>.
    $stack = ([string]$WebEvent.Data.stack).ToLower()
    $state = ([string]$WebEvent.Data.state).ToLower()
    $relay = [string]$WebEvent.Data.relay

    $prefixes = @{ blue = 'BlueSCC'; red = 'RedSCC'; center = 'MiddleStack' }
    $names = @{ blue = 'Blue SCC'; red = 'Red SCC'; center = 'Middle Stack' }
    if (-not $prefixes.ContainsKey($stack) -or $relay -notmatch '^[1-8]$' -or $state -notin @('on', 'blink', 'off')) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = 'Send stack (blue, red or center), relay (1 to 8) and state (on, blink or off).' }
        return
    }
    $name = $names[$stack]

    $config = $null
    if (Test-Path -Path './data/Stacklightconfig.json') {
        try { $config = Get-Content -Path './data/Stacklightconfig.json' -Raw | ConvertFrom-Json -ErrorAction Stop }
        catch {
            Write-PodeJsonResponse -StatusCode 500 -Value @{ success = $false; error = 'data/Stacklightconfig.json could not be read. Save the addresses again on Stack Setup.' }
            return
        }
    }
    $address = $config.($prefixes[$stack])
    $port = $config.($prefixes[$stack] + 'Port')
    if (-not $address) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = "No address is set for the $name. Set it on Stack Setup." }
        return
    }
    if ($port) { $address = "$($address):$port" }

    try {
        Invoke-RestMethod -Uri "http://$address/set/$relay/$state" -Method Post -TimeoutSec 3 -ErrorAction Stop | Out-Null
    }
    catch {
        Write-WZLog "$name at $address did not set relay $relay to $($state): $($_.Exception.Message)" -Level Warning -Source 'stacklight'
        Write-PodeJsonResponse -StatusCode 502 -Value @{ success = $false; error = "$name at $address did not respond correctly: $($_.Exception.Message)" }
        return
    }
    Write-PodeJsonResponse -Value @{ success = $true; message = "$name relay $relay set to $state" }
}
