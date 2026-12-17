{
            
            if (Test-Path -Path ./data/config.json) {
                $PlayerConfig = get-content -Path ./data/config.json | ConvertFrom-Json
            } else {
                #same local-mode default the music module uses at startup
                $PlayerConfig = [pscustomobject]@{"MusicPlayerIP" = "localhost"; "MusicPort" = "8880"}
            }
            $apiIPPort = $playerconfig.MusicPlayerIP + ":" + $playerconfig.MusicPort

            Lock-PodeObject -Name "playlistlock" -ScriptBlock {
                $Pindex = get-podestate -name "PlaylistConfig"
            }

            
            $pWalkin = $Pindex.'WalkIn'
            $pStartup = $Pindex.'Gamestartup'
            $pCrowdRally = $Pindex.'CrowdRally'
            $pInbetween = $Pindex.'Inbetween'
            $pWalkout = $Pindex.'Walkout'
            $pTeamIntro = $Pindex.'TeamIntro'
            $pGameOn = $Pindex.'GameOn'

            Lock-PodeObject -Name "currentlyplayingLock" -ScriptBlock{
                $player = $webevent.data.Player
                Set-PodeState -Name 'currentlyplaying' -Value @{"Player" = $player;}
            }
            $action = $WebEvent.Data.Player 
            $payload = New-Object -TypeName psobject
            $payload | Add-Member -MemberType NoteProperty -Name Player -Value $action

            
            switch ($action) {
                "Walkin" { 
                    $url = "http://$apiIPPort/api/playlists/$pWalkin/items/0%3A100?columns=%25title%25,%25artist%25,%25album%2"
                    Write-Debug $url
                    $playlist =(Invoke-RestMethod -Uri $url)
                    $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                    Invoke-RestMethod -Uri "http://$apiIPPort/api/player/play/$pWalkin/$index" -Method Post
                    $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pWalkin
        
                }
                "Startup" { 
                    $playlist =(Invoke-RestMethod -Uri "http://$apiIPPort/api/playlists/$pStartup/items/0%3A100?columns=%25title%25,%25artist%25,%25album%2")
                    $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                    Invoke-RestMethod -Uri "http://$apiIPPort/api/player/play/$pStartup/$index" -Method Post
                    $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pStartup

            }
                "Inbetween" {
                    $playlist = Invoke-RestMethod -Uri "http://$apiIPPort/api/playlists/$pInbetween/items/0%3A100?columns=%25title%25,%25artist%25,%25album%2"
                    $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                    Invoke-RestMethod -Uri "http://$apiIPPort/api/player/play/$pInbetween/$index" -Method Post
                    $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pInbetween
            }
                "TeamIntro" {
                    $playlist = Invoke-RestMethod -Uri "http://$apiIPPort/api/playlists/$pTeamIntro/items/0%3A100?columns=%25title%25,%25artist%25,%25album%2"
                    $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                    Invoke-RestMethod -Uri "http://$apiIPPort/api/player/play/$pTeamIntro/$index" -Method Post 
                    $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pTeamIntro 

                }
                "Gameon" {
                    $playlist = Invoke-RestMethod -Uri "http://$apiIPPort/api/playlists/$pGameOn/items/0%3A100?columns=%25title%25,%25artist%25,%25album%2"
                    $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                    Invoke-RestMethod -Uri "http://$apiIPPort/api/player/play/$pGameOn/$index" -Method Post
                    $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pGameOn
                }
                "WalkOut" {
                    $playlist =(Invoke-RestMethod -Uri "http://$apiIPPort/api/playlists/$pWalkOut/items/0%3A100?columns=%25title%25,%25artist%25,%25album%2")
                    $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                    Invoke-RestMethod -Uri "http://$apiIPPort/api/player/play/$pWalkOut/$index" -Method Post
                    $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pWalkout
        

                }
                "CrowdRally" {
                    $index = $Webevent.Data.Crowdrallysong
                    Invoke-RestMethod -Uri "http://$apiIPPort/api/player/play/$pCrowdRally/$index" -Method Post  
                    $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pCrowdRally

                }
                "pauseAll" {
                    Invoke-RestMethod -Uri "http://$apiIPPort/api/player/pause" -Method Post
            
                    $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value "Paused"
                        }
                Default {}  
            }        
            Write-PodeJsonResponse -Value $payload
        }