# Stress tests

```
pwsh ./tests/run.ps1                       # everything, about 3 minutes on 4 cores
pwsh ./tests/run.ps1 -Name Scoring,Admin   # only some files
```

You need Pode 2.x, Pester 5 or newer (`Install-Module Pester`), and rights to open port 80. On Linux
that means root. The addresses are `127.10.x.y`, which work as they are on Windows and Linux.

Each file starts copies of the server in the temp folder, so `data/` and `log/` here are never
touched. `support/MockField.ps1` plays the FMS, the light controllers and Beefweb, and can be told to
hang or fail. Set `WZ_KEEP=1` to keep the server copies and their logs for a look afterwards.

| File | Checks |
| --- | --- |
| `Scoring` | No point or foul is lost under load, bad scores are refused, displays always answer |
| `MatchFlow` | Whole matches: shifts, saved results, replays, lights, music, bursts and junk from the FMS |
| `FmsReconnect` | FMS started late, FMS restarted during a match, server reloaded after a match |
| `SlowMusic`, `SlowLights`, `BrokenLights` | A device that hangs or fails never delays the clock or scoring |
| `Admin` | Pages, settings files written by many people at once, log downloads, reloads, damaged state |
