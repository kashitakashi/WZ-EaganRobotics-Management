{
    # ?name=server_<time>.json  one backup of data/server.json, secrets masked, to load into the editor.
    . ([scriptblock]::Create($using:SysConfigCode))
    $path = Resolve-SysConfigBackup ([string]$WebEvent.Query['name'])
    if (-not $path) {
        Write-PodeJsonResponse -StatusCode 404 -Value @{ success = $false; error = 'No such backup' }
        return
    }
    try { $cfg = Read-SysConfig $path }
    catch {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = "That backup cannot be read: $($_.Exception.Message)" }
        return
    }
    $found = [System.Collections.Generic.List[string]]::new()
    $masked = Protect-SysConfig $cfg '' $found
    Write-PodeJsonResponse -Value @{ success = $true; name = (Split-Path $path -Leaf); text = (ConvertTo-SysConfigText $masked); secrets = @($found) } -Depth 4
}
