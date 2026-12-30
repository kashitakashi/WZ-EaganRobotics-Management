# Stop buttons on a Raspberry Pi

`estop_buttons.py` reads physical buttons and reports them to the management server, which passes
them to Cheesy Arena Lite v2 (see `../readme.md`). **Backup only:** teams still use their driver
station E-stop.

For buttons on a Pi that also runs stack lights or sensors, or to choose the pins from the server,
use `../../FieldPi/readme.md` instead of this program.

## Wiring

- Use the **normally closed (NC)** contact of each button: one side to the GPIO pin, the other to
  any ground pin. No resistor and no 3.3 V or 5 V wire.
- Pressing the button opens the circuit. So does a broken wire or a loose plug, and both count as a
  press.
- Use twist-to-release mushroom buttons for E-stops, so you can see which one was pressed.
- `pin` in the config is the **GPIO number**, not the position on the header. GPIO 4, 17, 22, 23,
  24, 25 and 27 are free on a Pi with nothing else attached. If the Pi also drives a relay board
  for stack lights, don't reuse its pins.
- Long wires next to motors or power cables can pick up noise. Use shielded cable, or optocouplers.

For a button with only a normally open contact add `"normally_closed": false`. A broken wire then
goes unnoticed, so avoid it for E-stops.

## Install

Use wired Ethernet: 2 seconds without contact counts as every button pressed.

```
sudo apt install python3-gpiozero
sudo mkdir -p /opt/estop-buttons
sudo cp estop_buttons.py /opt/estop-buttons/
sudo cp config.example.json /opt/estop-buttons/config.json
sudo nano /opt/estop-buttons/config.json      # server address, key, name and buttons
sudo chmod 600 /opt/estop-buttons/config.json
sudo cp estop-buttons.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now estop-buttons
journalctl -u estop-buttons -f
```

Each Pi needs its own `device` name. The example config is for the red side; for blue change the
name and use `B1` to `B3`. For a field E-stop use `"target": "field"` with type `estop`.

## Check before every event

1. `/arena/estop` lists the Pi as online with nothing pressed.
2. Press each button. The right station lights up there and shows the E-stop in Lite.
3. Unplug one button's wire. It must show as pressed.
4. Unplug the Pi's network cable. After 2 seconds all of its buttons must show as pressed.
