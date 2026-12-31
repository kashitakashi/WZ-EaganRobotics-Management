{
Lock-PodeObject -Name "FMSArenaStatusLock" -ScriptBlock {
    $arenaStatus = Get-PodeState -Name "FMSArenaStatus"
    if ($arenaStatus -is [string]) {$arenaStatus = $arenaStatus |ConvertFrom-Json} #a table until the FMS sends something
    $pos = $WebEvent.Parameters['pos']
    try {
        $payload = $arenaStatus.data.AllianceStations.$pos.Team.Id
    }
    catch {
        $payload = "ERR"
    }
    Write-PodeTextResponse $payload

}
}