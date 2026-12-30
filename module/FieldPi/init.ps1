# FieldPi module init - loaded automatically by WZ-Server-Core.ps1
# Pis are stored in ./data/fieldpis.json (see FieldPi-Common.ps1), not in Pode state, so their
# keys never end up in state.json. FieldPiLock guards that file. FieldPiCall lets one call to a
# Pi run at a time: a Pi that is off must not tie up the threads the software PLC depends on.
New-PodeLockable -Name 'FieldPiLock'
New-PodeLockable -Name 'FieldPiCall'
New-PodeLockable -Name 'FieldPiSource'
New-PodeLockable -Name 'FieldPiLogin'    # one SSH login at a time, see FieldPi-Ssh.ps1

# Installs the Pi services over SSH in the background, because that can take minutes
$null = Set-PodeState -Name 'FieldPiInstall' -Value @{ state = 'none' }
Add-PodeTask -Name 'FieldPiInstall' -FilePath './module/FieldPi/api/install-task.ps1'
