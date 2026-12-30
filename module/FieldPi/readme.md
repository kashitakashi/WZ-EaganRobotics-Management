# Field Pis

Chooses what each GPIO pin on the field's Raspberry Pis does: relays and stack lights, stop buttons
or score sensors. The page is **Field > Field Pis** (`/fieldpi`).

## Add a Pi

1. On the Pi, get [kashitakashi/rpi-networkgpio](https://github.com/kashitakashi/rpi-networkgpio) and run
   `sudo ./install-services.sh`. It prints an address, port and manager key.
2. Open **Field > E-Stops** and save the E-stop key in this browser. Changes need it.
3. On **Field > Field Pis**, enter the Pi's address and its SSH username and password. The server logs in
   once and reads the manager key itself. Or pick **Enter it myself** and type the key the installer printed.

About the SSH login:

- The user needs sudo rights, because only root can read the key. The password is not saved or logged.
- The page sends it to this server over plain HTTP, so only do this on the field network.
- The server must run on Linux with `openssh-client` installed, and SSH must be on at port 22 on the Pi.
- The first login trusts the Pi's SSH host key and keeps it in `data/fieldpi_known_hosts`. If the key
  changes later, for example after a new SD card, the page asks before it sends the password.

## Change pins

Pick a job for each pin, press **Review changes**, then **Apply**. The Pi restarts only the services
whose pins changed. If one of them doesn't stay up, it puts the old pins back and the page says so.

- **Check the wiring first.** A closed button on a pin that became a relay or LED output can damage the Pi.
- While Lite has a match running or not yet cleared, the server asks before it applies anything.
  Stop buttons count as pressed if their service is away for 2 seconds.
- **Remove from list** only makes the server forget the Pi. Its services keep running.
- The stack light code calls relays by number, so moving a relay to another pin needs no other change.

Pis are kept in `data/fieldpis.json`, including their manager keys.

## API

Everything that changes something needs the `X-EStop-Key` header.

| Call | Does |
| --- | --- |
| `GET /api/fieldpi/list` | Lists the Pis, without their keys |
| `POST /api/fieldpi/register` | Adds a Pi, after checking that it answers. Takes `name`, `host`, `port` and either `key` or `user` and `password` |
| `POST /api/fieldpi/:id/remove` | Removes it from the list |
| `GET /api/fieldpi/:id/pins` | Pins, jobs, service state and the last change's result |
| `POST /api/fieldpi/:id/pins` | Applies pins. 409 if a match is on (repeat with `"force": true`), or someone else changed them |
| `POST /api/fieldpi/:id/restart` | Restarts one service |

The server talks to one Pi at a time, so a Pi that hangs can't use up the threads that answer the
software PLC. Other calls get a 503 meanwhile, and the page repeats them.
