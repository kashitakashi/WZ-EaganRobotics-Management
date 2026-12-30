Import-Module -Name Pode -MaximumVersion 2.99.99
function out-TerminalLog {
    param (
        [string]$msg  
    )

    $date = "[{0:MM/dd/yy} {0:HH:mm:ss}]" -f (Get-Date)
    Write-Host $date $msg 
}
$DebugPreference = 'Continue'
# data and log are gitignored, so a fresh clone has neither; create them only if they are missing
foreach ($folder in @("./data", "./log")) {
    if (!(Test-Path -Path $folder -PathType Container)) {
        Write-Host "Creating missing folder $folder"
        New-Item -ItemType Directory -Path $folder | Out-Null
    }
}
if(Test-Path -Path "./data/server.json"){
    Write-Debug "Getting Server Config"
    $serverSettings = Get-Content -Path "./data/server.json"  |ConvertFrom-Json
}else {
    Write-Debug "Writing Server.JSON"
    Write-Host "server config file created update config to new settings"
    '{"server":"localhost","https":true,"FMS":"localhost","FMSConnect":true,"stacklight":false}'| Out-File -FilePath "./data/server.json" -Force
    # Make the HTTPS certificate now, so server.crt can go on other devices before the first start.
    # If this fails, the next start tries again and logs the reason.
    . ./WZ-Https.ps1
    try {
        Get-WZCertificate 'localhost' | Out-Null
        Write-Host "HTTPS certificate created in ./data/https"
    } catch { Write-Host "HTTPS certificate not created: $($_.Exception.Message)" }
    exit 99 
}
    Write-Debug "Getting loading Server Config"
$podeServer = $serverSettings.server
$FMSAddress = $serverSettings.FMS #address to pull websocket for CA
 Write-Host "starting PODE Server"
# The System module (/system) writes "restart" or "shutdown" here just before it stops Pode.
$exitFile = "./data/.server-exit"
if (Test-Path $exitFile) { Remove-Item $exitFile -Force }
Start-PodeServer -Threads 4 -EnablePool WebSockets -FilePath ".\WZ-Server-Core.ps1"

# Exit codes, read by start-server.ps1:
#   0  stopped (Ctrl+C, or Shut down on /system)
#   3  restart asked for on /system; start-server.ps1 starts the server again
#   99 first run, data/server.json was just written (see above)
if (Test-Path $exitFile) {
    $exitReason = (Get-Content $exitFile -Raw).Trim()
    Remove-Item $exitFile -Force
    if ($exitReason -eq "restart") {
        Write-Host "Restart requested from /system"
        exit 3
    }
    Write-Host "Shutdown requested from /system"
}
exit 0

