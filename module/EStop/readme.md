# EStop module

Holds an E-stop and A-stop for each station, and an E-stop for the whole field, as arena
state. A separate program, the software PLC, passes that state to **Cheesy Arena Lite v2**.

> **Backup only.** A press goes through the network, this server and the software PLC before it
> reaches Lite. Teams still use their driver station E-stop, and someone stays at Lite's abort
> button.

```
button or /arena/estop  ->  management server  <-  soft-plc.ps1  <-  Cheesy Arena Lite
        HTTP                  (the state)            HTTP     Modbus TCP, port 502
```

## Set up

1. Start the management server. The first start writes a random key to `data/estop.json`.
2. Start the software PLC on the same machine, as root because it uses port 502:

   ```
   pwsh ./module/EStop/soft-plc.ps1
   ```

   Or as a service that starts at boot:

   ```
   cp deploy/systemd/wz-softplc.service /etc/systemd/system/
   systemctl daemon-reload
   systemctl enable --now wz-softplc
   journalctl -u wz-softplc -f
   ```

3. In Lite, open Setup > Settings and set the PLC address to that machine's IP.
4. Open `/arena/estop`, enter the key, and check that all three status labels are green.
5. Before every event, press each stop and check it in Lite. Leave the PLC address blank to go
   back to running without it.

To run the software PLC on another machine, pass `-Server http://<management server>` and set
the `WZ_ESTOP_KEY` environment variable to the key.

## Physical buttons

`pi/estop_buttons.py` runs on a Raspberry Pi and reports real buttons to this server. Wiring and
setup are in `pi/readme.md`. A physical button counts as pressed while it is pushed in; the page
shows it but cannot clear it. Each Pi is remembered, so one that is switched off counts as
pressed until it is back or you press **Remove** on `/arena/estop`.

## API

`GET /api/arena/estop` returns the state and needs no key, so displays can use it. `plc.coils`
holds the lights Lite is asking for (`green`, `orange`, `red`, `blue`, `buzzer`, `fieldReset`,
`awardsMode`), or null when Lite is not connected. `field` and `stations` include physical buttons; `clearable` leaves them out, and
`devices` lists the button Pis. Red and blue mean that alliance is **not** ready.

`POST /api/arena/estop` presses or clears a stop, with the key in the `X-EStop-Key` header:

```
curl -X POST http://<server>/api/arena/estop -H "X-EStop-Key: <key>" \
     -H "Content-Type: application/json" -d '{"target":"R1","type":"estop","action":"press"}'
```

| Field | Values |
| --- | --- |
| `target` | `R1` `R2` `R3` `B1` `B2` `B3` `field`, or `all` (clear only) |
| `type` | `estop` (default) or `astop` |
| `action` | `press` or `clear` |

A press stays on until something clears it, including over a restart. Clear A-stops before the
next match, or Lite will not start it. Hardware should repeat the call until it gets a 200.

## What happens when something fails

| Failure | Result |
| --- | --- |
| Management server stops, restarts or hangs for 2 s | The field E-stop is reported as pressed. **Lite aborts a running match**, or ends a timeout. It clears once the server has answered steadily for 5 s, about 25 s after a server restart. |
| Software PLC stops, or loses its link to Lite | Lite keeps the last values and **does not stop the match**. New presses do nothing. The page shows a red warning. |
| A button Pi is silent for 2 s (power, network, program) | All of its buttons count as pressed. For a field button that **aborts the match**. |
| Other hardware that calls `POST /api/arena/estop` dies | Nothing is noticed: the server only knows what it is told. |
| `data/estop-state.json` is damaged | The server starts with the field E-stop pressed. |

So don't restart the server, or turn this module off, during a match while Lite's PLC address is set.
`/system` has no login, so anyone on the network can restart the server.

## What Lite is told

Lite v2 only starts a match with a healthy PLC, the FTA ready switch on and all four I/O blocks
connected. The software PLC always reports those as good, so **Lite's FTA ready check does
nothing** with this setup. Station Ethernet is always reported as unplugged, as it is when Lite has no
PLC, so team signs still say "Connect PC" before a match.

Lite v1 orders its inputs differently and is not supported.
