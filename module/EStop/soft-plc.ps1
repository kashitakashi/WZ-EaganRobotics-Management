# Software PLC for Cheesy Arena Lite v2.
#
#   pwsh ./module/EStop/soft-plc.ps1
#
# Answers Lite as if it were the field PLC (Modbus TCP, port 502) with the stops held by the
# management server. Runs as its own process. Set Lite's PLC address (Setup > Settings) to
# this machine's IP. The input and coil order below is from cheesy-arena-lite v2 plc/plc.go;
# v1 uses a different order and will not work with this.
#
# If the management server has not answered for -TimeoutMs, the field E-stop is reported as
# pressed, which makes Lite abort a running match. It clears after the server has answered without
# a miss for -SteadyMs: a server that just started can still stall, and would stop the next match.
param(
    # Management server URL. Default: the address in data/server.json.
    [string] $Server = '',
    # E-stop key. Default: read from data/estop.json, so only needed on another machine.
    [string] $Key = $env:WZ_ESTOP_KEY,
    [string] $Listen = '0.0.0.0',
    [int] $Port = 502,
    [int] $PollMs = 200,
    [int] $TimeoutMs = 2000,
    [int] $SteadyMs = 5000
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path

function Write-Log([string]$Text) { Write-Host ('[{0:MM/dd/yy HH:mm:ss}] [soft-plc] {1}' -f (Get-Date), $Text) }

if (-not $Server) {
    $address = ''
    try { $address = [string](Get-Content (Join-Path $root 'data/server.json') -Raw | ConvertFrom-Json).server } catch { }
    # a wildcard bind address is not one we can call
    if (-not $address -or $address -in @('*', '+', '0.0.0.0')) { $address = '127.0.0.1' }
    $Server = "http://$address"
}
$url = $Server.TrimEnd('/') + '/api/arena/estop/plc'

function Get-Key {
    if ($Key) { return $Key }
    try { return [string](Get-Content (Join-Path $root 'data/estop.json') -Raw | ConvertFrom-Json).key } catch { return '' }
}

# ---- The PLC's memory ----------------------------------------------------------------
# Discrete inputs. Stops are wired so that true = safe and false = pressed.
#   0 field E-stop | 1-12 E-stop, A-stop for red 1, 2, 3, blue 1, 2, 3
#   13-18 station Ethernet | 19 FTA ready
$inputCount = 20
$inputs = [bool[]]::new($inputCount)     # all false: everything pressed until the first answer
$inputs[19] = $true
# Holding register 0: one bit for each of the four I/O blocks, all connected.
$registers = [uint16[]]@(15)
# 0 heartbeat, 1 match reset, 2 green, 3 orange, 4 red, 5 blue, 6 buzzer, 7 field reset, 8 awards
$coils = [bool[]]::new(9)

# Copies the server's answer into the inputs. Throws if any value is missing, so a wrong or
# partial answer counts as no answer.
function Set-Inputs($State) {
    $new = [bool[]]::new($inputCount)
    if ($State.field -isnot [bool]) { throw 'answer has no field E-stop' }
    $new[0] = -not $State.field
    $i = 1
    foreach ($s in @('R1', 'R2', 'R3', 'B1', 'B2', 'B3')) {
        foreach ($t in @('estop', 'astop')) {
            $v = $State.stations.$s.$t
            if ($v -isnot [bool]) { throw "answer has no $s $t" }
            $new[$i++] = -not $v
        }
    }
    # 13-18 stay false: this has no way to know whether a cable is plugged in
    $new[19] = $true
    [Array]::Copy($new, $script:inputs, $inputCount)
}

# ---- Modbus --------------------------------------------------------------------------
function Get-U16([byte[]]$B, [int]$At) { return ([int]$B[$At] -shl 8) -bor $B[$At + 1] }

function ConvertTo-BitBytes([bool[]]$Bits, [int]$Start, [int]$Count) {
    $out = [byte[]]::new([math]::Floor(($Count + 7) / 8))
    for ($i = 0; $i -lt $Count; $i++) {
        if ($Bits[$Start + $i]) { $b = $i -shr 3; $out[$b] = $out[$b] -bor (1 -shl ($i -band 7)) }
    }
    return , $out
}

# Takes a request PDU (function code + data) and returns the response PDU.
function Get-ModbusReply([byte[]]$Pdu) {
    $fn = $Pdu[0]
    if ($fn -notin @(1, 2, 3, 15)) { return , [byte[]]@(($fn -bor 0x80), 1) }   # illegal function
    if ($Pdu.Length -lt 5) { return , [byte[]]@(($fn -bor 0x80), 3) }           # illegal value
    $start = Get-U16 $Pdu 1
    $count = Get-U16 $Pdu 3
    $size = switch ($fn) { 1 { $coils.Length } 2 { $inputs.Length } 3 { $registers.Length } 15 { $coils.Length } }
    if ($count -lt 1) { return , [byte[]]@(($fn -bor 0x80), 3) }
    if ($start + $count -gt $size) { return , [byte[]]@(($fn -bor 0x80), 2) }   # illegal address

    switch ($fn) {
        { $_ -in 1, 2 } {
            $bits = if ($fn -eq 1) { $coils } else { $inputs }
            $data = ConvertTo-BitBytes $bits $start $count
            return , [byte[]](@($fn, $data.Length) + $data)
        }
        3 {
            $out = [System.Collections.Generic.List[byte]]::new()
            $out.Add(3); $out.Add($count * 2)
            for ($i = 0; $i -lt $count; $i++) {
                $out.Add($registers[$start + $i] -shr 8); $out.Add($registers[$start + $i] -band 0xFF)
            }
            return , $out.ToArray()
        }
        15 {
            $need = [math]::Floor(($count + 7) / 8)
            if ($Pdu.Length -lt 6 + $need -or $Pdu[5] -ne $need) { return , [byte[]]@(0x8F, 3) }
            for ($i = 0; $i -lt $count; $i++) {
                $coils[$start + $i] = ($Pdu[6 + ($i -shr 3)] -band (1 -shl ($i -band 7))) -ne 0
            }
            return , [byte[]]$Pdu[0..4]
        }
    }
}

# Reads what a client sent and answers every complete request.
# Returns $false when the connection should be closed.
function Update-Client($Client) {
    $sock = $Client.Socket
    # readable with nothing to read means the other end closed the connection
    if ($sock.Poll(0, [System.Net.Sockets.SelectMode]::SelectRead) -and $sock.Available -eq 0) { return $false }
    if ($sock.Available -gt 0) {
        $chunk = [byte[]]::new([math]::Min($sock.Available, 4096))
        $n = $sock.Receive($chunk)
        for ($i = 0; $i -lt $n; $i++) { $Client.Buffer.Add($chunk[$i]) }
    }
    # Header: transaction (2), protocol = 0 (2), length of the rest (2), unit (1), then the PDU
    while ($Client.Buffer.Count -ge 8) {
        $head = $Client.Buffer.GetRange(0, 7).ToArray()
        $len = Get-U16 $head 4
        if ((Get-U16 $head 2) -ne 0 -or $len -lt 2 -or $len -gt 254) { return $false }
        if ($Client.Buffer.Count -lt 6 + $len) { break }
        $reply = Get-ModbusReply ($Client.Buffer.GetRange(7, $len - 1).ToArray())
        $Client.Buffer.RemoveRange(0, 6 + $len)
        $out = [byte[]](@($head[0], $head[1], 0, 0, (($reply.Length + 1) -shr 8), (($reply.Length + 1) -band 0xFF), $head[6]) + $reply)
        [void]$sock.Send($out)
        $Client.Last = $clock.ElapsedMilliseconds
    }
    return $true
}

# ---- Main loop -----------------------------------------------------------------------
$handler = [System.Net.Http.SocketsHttpHandler]::new()
$handler.UseProxy = $false
$http = [System.Net.Http.HttpClient]::new($handler)
$http.Timeout = [timespan]::FromMilliseconds([math]::Max(250, [math]::Floor($TimeoutMs / 2)))

$clock = [System.Diagnostics.Stopwatch]::StartNew()
$listener = $null
$clients = [System.Collections.Generic.List[object]]::new()
$request = $null; $requestAt = 0
$lastGood = -1          # when the newest good answer was asked for
$steadyFrom = -1        # start of the current run of good answers, or -1
$lastError = 'no answer yet'
$failed = $null         # $true while the server is out of reach; $null before we know
$liteWas = $false

Write-Log "Management server: $url"
try {
    while ($true) {
        $now = $clock.ElapsedMilliseconds

        # 1. Ask the server for the stops, one request at a time
        if ($request -and $request.IsCompleted) {
            try {
                $resp = $request.GetAwaiter().GetResult()
                $text = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
                $code = [int]$resp.StatusCode
                $resp.Dispose()
                if ($code -eq 401) { throw 'the server refused the E-stop key' }
                if ($code -eq 404) { throw 'the EStop module is not loaded on the server' }
                if ($code -ne 200) { throw "the server answered HTTP $code" }
                Set-Inputs ($text | ConvertFrom-Json)
                $lastGood = $requestAt
                if ($steadyFrom -lt 0) { $steadyFrom = $now }
            }
            catch { $steadyFrom = -1; $lastError = $_.Exception.GetBaseException().Message }
            $request = $null
        }
        $lite = [bool]($clients | Where-Object { $now - $_.Last -lt 1000 })
        if (-not $request -and ($requestAt -eq 0 -or $now - $requestAt -ge $PollMs)) {
            $msg = [System.Net.Http.HttpRequestMessage]::new('POST', $url)
            [void]$msg.Headers.TryAddWithoutValidation('X-EStop-Key', (Get-Key))
            $body = @{ lite = $lite; coils = $coils } | ConvertTo-Json -Compress
            $msg.Content = [System.Net.Http.StringContent]::new($body, [Text.Encoding]::UTF8, 'application/json')
            $request = $http.SendAsync($msg)
            $requestAt = [math]::Max(1, $now)
        }

        # 2. No good answer for too long: report the field E-stop as pressed
        $isStale = if ($lastGood -lt 0) { $now -ge $TimeoutMs } else { $now - $lastGood -ge $TimeoutMs }
        if ($isStale) {
            $steadyFrom = -1
            $inputs[0] = $false
            if ($failed -ne $true) { Write-Log "FIELD E-STOP PRESSED: management server not answering ($lastError)"; $failed = $true }
        }
        elseif ($failed -eq $true -and ($steadyFrom -lt 0 -or $now - $steadyFrom -lt $SteadyMs)) { $inputs[0] = $false }
        elseif ($lastGood -ge 0 -and $failed -ne $false) { Write-Log 'Management server is answering'; $failed = $false }

        # 3. Start listening once the real state is known (or known to be out of reach), so a
        #    restart of this program does not hand Lite a false E-stop in the middle of a match
        if (-not $listener -and $null -ne $failed) {
            $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Parse($Listen), $Port)
            $listener.Start()
            Write-Log "Listening for Cheesy Arena Lite on $($Listen):$Port"
        }

        # 4. Answer Lite
        while ($listener -and $listener.Pending()) {
            $sock = $listener.AcceptSocket()
            $sock.NoDelay = $true
            $sock.SendTimeout = 500
            $clients.Add([pscustomobject]@{ Socket = $sock; Buffer = [System.Collections.Generic.List[byte]]::new(); Last = $now })
            Write-Log "Connection from $($sock.RemoteEndPoint)"
        }
        foreach ($c in $clients.ToArray()) {
            $keep = $false
            try { $keep = (Update-Client $c) -and ($now - $c.Last -lt 10000) } catch { }
            if (-not $keep) { $c.Socket.Dispose(); [void]$clients.Remove($c) }
        }
        if ($lite -ne $liteWas) {
            Write-Log $(if ($lite) { 'Cheesy Arena Lite connected' } else { 'Cheesy Arena Lite stopped asking' })
            $liteWas = $lite
        }
        Start-Sleep -Milliseconds 5
    }
}
finally {
    foreach ($c in $clients) { $c.Socket.Dispose() }
    if ($listener) { $listener.Stop() }
}
