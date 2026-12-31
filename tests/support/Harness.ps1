# Helpers for the stress tests. Dot-source in BeforeAll.
#
# Each test file runs its own copy of the server (in a temp folder, so data/ and log/ here
# are never touched) on its own loopback address, with its own MockField.ps1. The server
# always uses port 80, so ports are the same and only the 127.x.y.z address differs.

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$Pwsh = (Get-Process -Id $PID).Path
$Http = [System.Net.Http.HttpClient]::new([System.Net.Http.SocketsHttpHandler]@{ UseProxy = $false; AllowAutoRedirect = $false; MaxConnectionsPerServer = 64 })
$Http.Timeout = [TimeSpan]::FromSeconds(30)

function Wait-Until([scriptblock]$Condition, [double]$Seconds = 10, [int]$PollMs = 100) {
    $until = [datetime]::UtcNow.AddSeconds($Seconds)
    do {
        # a condition that only came true after the deadline is a failure too
        try { if (& $Condition) { return ([datetime]::UtcNow -le $until) } } catch { }
        Start-Sleep -Milliseconds $PollMs
    } while ([datetime]::UtcNow -lt $until)
    return $false
}

function Start-Pwsh([string[]]$Arguments, [string]$WorkDir, [string]$Log) {
    Start-Process -FilePath $Pwsh -ArgumentList (@('-NoProfile', '-File') + $Arguments) -WorkingDirectory $WorkDir -PassThru `
        -RedirectStandardOutput $Log -RedirectStandardError "$Log.err"
}

function Start-MockField([string]$Ip, [int]$DelayMs = 0, [int]$Threads = 8) {
    $log = Join-Path ([IO.Path]::GetTempPath()) "wz-mock-$Ip-$([guid]::NewGuid().ToString('N')).log"
    $p = Start-Pwsh @((Join-Path $RepoRoot 'tests/support/MockField.ps1'), '-Ip', $Ip, '-DelayMs', $DelayMs, '-Threads', $Threads) $RepoRoot $log
    $field = [pscustomobject]@{ Ip = $Ip; Process = $p; Log = $log }
    if (-not (Wait-Until { (Invoke-Req "http://$($Ip):9100/mock/ready" -TimeoutSec 3).Code -eq 200 } 60)) {
        Stop-Field $field
        throw "The mock field did not start on $Ip"
    }
    return $field
}

function Stop-Field($Field) {
    if (-not $Field) { return }
    if (-not $Field.Process.HasExited) { $Field.Process.Kill($true); $Field.Process.WaitForExit() }
    Remove-Item $Field.Log, "$($Field.Log).err" -ErrorAction SilentlyContinue
}

# $Settings overrides data/server.json. The field's devices are only used if $FieldIp is given.
function Start-WZServer([string]$Ip, [string]$FieldIp, [hashtable]$Settings = @{}, [string[]]$ModulesOff = @(), [string]$SavedState) {
    $probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Parse($Ip), 80)
    try { $probe.Start() } catch { throw "Port 80 on $Ip is not free to test on (it is in use, or needs admin rights): $_" } finally { $probe.Stop() }

    $dir = Join-Path ([IO.Path]::GetTempPath()) "wz-stress-$([guid]::NewGuid().ToString('N'))"
    New-Item -ItemType Directory -Path "$dir/data", "$dir/log" | Out-Null
    Copy-Item -Path "$RepoRoot/*.ps1" -Destination $dir
    foreach ($d in 'module', 'views', 'public', 'deploy') { Copy-Item -Path "$RepoRoot/$d" -Destination $dir -Recurse }

    $config = @{ server = $Ip; https = $false; FMS = $(if ($FieldIp) { $FieldIp } else { $Ip }); FMSConnect = [bool]$FieldIp; stacklight = $false; disabledModules = $ModulesOff }
    foreach ($k in $Settings.Keys) { $config[$k] = $Settings[$k] }
    $config | ConvertTo-Json | Set-Content "$dir/data/server.json"
    if ($FieldIp) {
        @{ MusicPlayerIP = $FieldIp; MusicPort = '9100' } | ConvertTo-Json | Set-Content "$dir/data/config.json"
        @{ BlueSCC = $FieldIp; RedSCC = $FieldIp; MiddleStack = $FieldIp; BlueSCCPort = '9100'; RedSCCPort = '9100'; MiddleStackPort = '9100' } |
            ConvertTo-Json | Set-Content "$dir/data/Stacklightconfig.json"
    }
    if ($SavedState) { Set-Content "$dir/data/state.json" $SavedState }
    $server = [pscustomobject]@{ Ip = $Ip; Url = "http://$Ip"; Dir = $dir; Log = "$dir/console.txt"; Process = (Start-Pwsh @("$dir/server.ps1") $dir "$dir/console.txt") }
    if (-not (Wait-Until { (Invoke-Req "$($server.Url)/api/arena/test" -TimeoutSec 3).Code -eq 200 } 60)) {
        $text = Get-Content $server.Log -Tail 30 -ErrorAction SilentlyContinue | Out-String
        Stop-WZServer $server
        throw "The server did not start on $Ip`n$text"
    }
    return $server
}

# Calls $Path, which should restart the server in place, and waits for the new start to answer.
# A new boot id is needed: the old server keeps answering for a moment.
function Restart-InPlace($Server, [string]$Path) {
    $boot = (Invoke-Req "$($Server.Url)/api/system/info").Json.bootId
    if (-not $boot) { return $false }
    Invoke-Req "$($Server.Url)$Path" -TimeoutSec 5 | Out-Null
    Wait-Until { $b = (Invoke-Req "$($Server.Url)/api/system/info" -TimeoutSec 3).Json.bootId; $b -and $b -ne $boot } 45
}

function Stop-WZServer($Server) {
    if (-not $Server) { return }
    if (-not $Server.Process.HasExited) { $Server.Process.Kill($true); $Server.Process.WaitForExit() }
    if ($env:WZ_KEEP) { Write-Host "Kept $($Server.Dir)" } else { Remove-Item $Server.Dir -Recurse -Force -ErrorAction SilentlyContinue }
}

# --- HTTP ---------------------------------------------------------------------------------

function New-Req([string]$Url, [string]$Method = 'GET', $Body) {
    $m = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::new($Method), $Url)
    if ($null -ne $Body) {
        $json = if ($Body -is [string]) { $Body } else { $Body | ConvertTo-Json -Depth 12 -Compress }
        $m.Content = [System.Net.Http.StringContent]::new($json, [Text.Encoding]::UTF8, 'application/json')
    }
    return $m
}

# One request. Never throws: Code is 0 when nothing answered.
function Invoke-Req([string]$Url, [string]$Method = 'GET', $Body, [int]$TimeoutSec = 30) {
    try {
        $r = $Http.SendAsync((New-Req $Url $Method $Body), [Threading.CancellationTokenSource]::new($TimeoutSec * 1000).Token).GetAwaiter().GetResult()
        $text = $r.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        $json = $null; try { $json = $text | ConvertFrom-Json -ErrorAction Stop } catch { }
        return [pscustomobject]@{ Code = [int]$r.StatusCode; Text = $text; Json = $json }
    } catch { return [pscustomobject]@{ Code = 0; Text = "$_"; Json = $null } }
}

# Sends all requests with at most $Parallel in flight. $Requests: @{ Url; Method; Body }.
# Returns Codes (status code -> count), Failed (0 or 5xx), P95 and Max in ms.
function Invoke-Burst([hashtable[]]$Requests, [int]$Parallel = 32) {
    $results = $Requests | ForEach-Object -ThrottleLimit $Parallel -Parallel {
        $http = $using:Http
        $m = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::new($(if ($_.Method) { $_.Method } else { 'GET' })), $_.Url)
        if ($_.Body) { $m.Content = [System.Net.Http.StringContent]::new($_.Body, [Text.Encoding]::UTF8, 'application/json') }
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $code = try { $r = $http.SendAsync($m).GetAwaiter().GetResult(); [int]$r.StatusCode; $r.Dispose() } catch { 0 }
        [pscustomobject]@{ Code = $code; Ms = $sw.Elapsed.TotalMilliseconds }
    }
    $codes = @{}
    foreach ($r in $results) { $codes[$r.Code] = 1 + [int]$codes[$r.Code] }
    $ms = @($results.Ms | Sort-Object)
    return [pscustomobject]@{
        Codes = $codes; Count = $ms.Count
        Failed = @($results | Where-Object { $_.Code -eq 0 -or $_.Code -ge 500 }).Count
        P95 = [int]$ms[[Math]::Floor(($ms.Count - 1) * 0.95)]; Max = [int]$ms[-1]
    }
}

# --- FMS messages -------------------------------------------------------------------------
# FMS MatchState: 0 pre-match, 3 auto, 4 pause, 5 teleop, 6 post-match

function Send-Fms($Field, [string]$Type, $Data) {
    $r = Invoke-Req "http://$($Field.Ip):9100/mock/emit" POST @{ type = $Type; data = $Data }
    if ($r.Code -ne 200) { throw "The mock FMS could not send: $($r.Text)" }
}
function Send-MatchTime($Field, [int]$State, [int]$Sec) { Send-Fms $Field 'matchTime' @{ MatchState = $State; MatchTimeSec = $Sec } }
function Send-ArenaStatus($Field, [int]$MatchId = 1, [int]$State = 0, [int]$FirstTeam = 101) {
    $stations = [ordered]@{}; $team = $FirstTeam
    foreach ($p in 'R1', 'R2', 'R3', 'B1', 'B2', 'B3') {
        $stations[$p] = @{ Team = @{ Id = $team++ }; Bypass = $false; DSConn = @{ RobotLinked = $true; Enabled = $false } }
    }
    Send-Fms $Field 'arenaStatus' @{ MatchId = $MatchId; MatchState = $State; CanStartMatch = $true; AllianceStations = $stations }
}

# What the station sign shows is read from the match clock the server keeps.
function Get-MatchState($Server) { (Invoke-Req "$($Server.Url)/api/arena/station/R1").Json.matchState }
function Get-Points($Server) { (Invoke-Req "$($Server.Url)/api/arena/points").Json }
function Set-TestMode($Server, [bool]$On) { Invoke-Req "$($Server.Url)/api/arena/test" POST @{ value = "$On" } | Out-Null }
# The server connects to the FMS while it starts. Send until something arrives.
function Connect-Fms($Server, $Field, [double]$Seconds = 20) {
    Wait-Until { Send-MatchTime $Field 0 0; Start-Sleep -Milliseconds 200; $null -ne (Get-MatchState $Server) } $Seconds
}
