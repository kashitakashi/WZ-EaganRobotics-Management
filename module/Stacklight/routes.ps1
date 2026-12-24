# Stacklight module routes - loaded automatically by WZ-Server-Core.ps1

Add-PodeRoute -Path "/api/arena/Stack/config" -Method Get,post -FilePath "./module/Stacklight/api/Config.ps1"

Add-PodeRoute -Path "/api/arena/Stack/test" -Method Post -FilePath "./module/Stacklight/api/TestLights.ps1"
