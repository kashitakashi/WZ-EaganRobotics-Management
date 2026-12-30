{
    . ./module/DMX/Dmx-Common.ps1
    try { $config = Lock-PodeObject -Name 'DmxLock' -Return -ScriptBlock { Get-DmxConfig } }
    catch {
        Write-PodeJsonResponse -StatusCode 500 -Value @{ success = $false; error = $_.Exception.Message }
        return
    }
    $s = $config.settings
    $now = [datetime]::UtcNow
    $nodes = @([WzDmxEngine]::Nodes() | Sort-Object Ip | ForEach-Object {
        @{ ip = $_.Ip; name = $_.Name; universes = @($_.Universes); age = [int]($now - $_.LastSeen).TotalSeconds }
    })
    Write-PodeJsonResponse -Depth 8 -Value @{
        success  = $true
        settings = @{
            enabled = $s.enabled; protocol = $s.protocol; address = $s.address
            startUniverse = $s.startUniverse; priority = $s.priority; startScene = $s.startScene
        }
        error    = [WzDmxEngine]::Error
        nodes    = $nodes
        # the node is polled every 3 seconds; only Art-Net nodes answer
        answered = [bool]($nodes | Where-Object { $_.ip -eq $s.address -and $_.age -le 10 })
        master   = [int][math]::Round([WzDmxEngine]::Master * 100)
        blackout = [WzDmxEngine]::Blackout
        fixtures = @($config.fixtures | ForEach-Object {
            @{ id = $_.id; name = $_.name; output = $_.output; address = $_.address
               channels = @($_.channels); levels = @(Get-DmxFixtureLevels $_) }
        })
        scenes   = @($config.scenes | ForEach-Object { @{ id = $_.id; name = $_.name; fade = $_.fade } })
    }
}
