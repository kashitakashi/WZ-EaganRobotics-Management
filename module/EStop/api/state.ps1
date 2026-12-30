{
    . ./module/EStop/EStop-Common.ps1
    $out = Lock-PodeObject -Name 'EStopLock' -Return -ScriptBlock {
        Get-ESPublic -State (Get-PodeState -Name 'EStop') -Plc (Get-PodeState -Name 'EStopPlc') | ConvertTo-Json -Depth 5
    }
    Write-PodeJsonResponse -Value $out
}
