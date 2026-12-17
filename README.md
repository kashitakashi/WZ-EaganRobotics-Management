# EaganRoboticsMangementServer
 This is the base management server for Eagan Robotics Week Zero for mangment of equipment all in one plane
Developed in Powershell using the PODE Module.

## Running

```
pwsh ./start-server.ps1
```

The first run writes `data/server.json` and stops; edit it and run again.
`start-server.ps1` keeps the server running across restarts from the Server Admin page (`/system`).
`./server.ps1` still works on its own, but then a restart only reloads Pode in place.
See `module/System/readme.md`.

To run it as a service in the LXC container (starts at boot, works with Restart and Shut down on `/system`), see `deploy/systemd/README.md`.
