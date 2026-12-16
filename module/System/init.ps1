# System module init - loaded automatically by WZ-Server-Core.ps1
# One git command at a time: a pull and a branch switch must never run together.
New-PodeLockable -Name "SystemGitLock"
