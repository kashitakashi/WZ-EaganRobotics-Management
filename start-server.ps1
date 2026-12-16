# Starts the WZ management server and keeps it running across restarts.
#
#   pwsh ./start-server.ps1
#
# Use this instead of ./server.ps1 when you want the Restart button on /system to do a
# full restart: it runs server.ps1 in a new PowerShell process and starts it again
# whenever it exits with code 3. A new process loads every changed file, including
# server.ps1 and WZ-Server-Core.ps1, so this is the restart to use after a git pull.
#
# Any other exit ends the loop:
#   0   Ctrl+C or Shut down on /system
#   99  first run: data/server.json was created, edit it and run this script again
#   other  the server stopped with an error; the code is passed on
#
# Run ./server.ps1 directly and Restart on /system reloads Pode in place instead.
param(
    # Seconds to wait before starting again, so port 80 is free.
    [int] $RestartDelay = 2
)

$restartCode = 3   # keep in step with server.ps1 and module/System/System-Common.ps1
Set-Location -Path $PSScriptRoot
$pwshPath = (Get-Process -Id $PID).Path
$env:WZ_SUPERVISOR = '1'

while ($true) {
    & $pwshPath -NoProfile -File (Join-Path $PSScriptRoot 'server.ps1')
    $code = $LASTEXITCODE

    if ($code -eq $restartCode) {
        Write-Host "[start-server] Restart requested, starting again in $RestartDelay s"
        Start-Sleep -Seconds $RestartDelay
    } elseif ($code -eq 99) {
        Write-Host "[start-server] data/server.json was created. Edit it, then run start-server.ps1 again."
        exit 99
    } else {
        Write-Host "[start-server] Server stopped (exit code $code)."
        exit $code
    }
}
