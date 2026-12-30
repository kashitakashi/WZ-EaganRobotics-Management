# Field Pis

Chooses what each GPIO pin on the field's Raspberry Pis does: relays and stack lights, stop buttons
or score sensors. The page is **Field > Field Pis** (`/fieldpi`).

## Add a Pi

1. Turn SSH on for the Pi and connect it to the field network. For a first install it also needs internet
   access, unless its Python packages (Flask, requests, RPi.GPIO, gpiozero) are already there.
2. Open **Field > E-Stops** and save the E-stop key in this browser. Changes need it.
3. On **Field > Field Pis**, enter the Pi's address and its SSH username and password. The server logs in, installs
   the services if they are missing, and reads the manager key.
4. Choose the Pi's pins. A service runs once it has a pin, so the button service starts when you assign the first button.

To install by hand instead, run `sudo ./install-services.sh` from rpi-networkgpio on the Pi, pick **Enter it myself**
and type the key it prints.

About the install:

- The server downloads the newest rpi-networkgpio from GitHub and copies it to `/opt/rpi-networkgpio` on the Pi. No pins are assigned at first, because
  driving a pin that has a button on it can damage the Pi.
- If the Pi already runs `ledout`, `sensorin`, `estop` or `estop-buttons` from another folder, the page asks before it
  replaces them. Lights and sensors then start with the standard pins; stop buttons have to be assigned again. The old
  unit files stay in `/etc/systemd/system` as `<name>.service.before-fieldpi`.
- It keeps going on the Pi if the connection drops. Its log is `/var/log/fieldpi-install.log` there.
- It does not update a Pi that already has the services.

## Where the Pi programs come from

`source.json` names the repo and branch. The server fetches it before each install and keeps a clone in
`data/rpi-networkgpio.git`. If that fails it uses the version it downloaded last, or else the copy in `pi/`, and the page
says so.

While that repo is private, the server needs a deploy key to read it:

1. On **Field > Field Pis**, under **GitHub access**, press **Create deploy key** and then **Copy key**.
2. Open **Add it on GitHub**, paste the key, leave "Allow write access" off and save. You need admin rights on the repo.
3. Press **Test access**.

The private half stays on the server in `data/fieldpi_deploy_key`. To replace the key, delete that file and its `.pub`, create
a new one and remove the old one on GitHub. A public repo needs none of this. The server must be able to reach github.com on
port 22 for the deploy key to work.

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
| `POST /api/fieldpi/register` | Adds a Pi, after checking that it answers. Takes `name`, `host`, `port` and either `key` or `user` and `password`. 202 if it started an install |
| `GET /api/fieldpi/install` | State of the newest install: `none`, `running`, `ok` or `failed` |
| `POST /api/fieldpi/:id/remove` | Removes it from the list |
| `GET /api/fieldpi/source` | The repo and this server's public deploy key |
| `POST /api/fieldpi/source/key` | Makes the deploy key if there is none |
| `POST /api/fieldpi/source/test` | Checks that the server can read the repo |
| `GET /api/fieldpi/:id/pins` | Pins, jobs, service state and the last change's result |
| `POST /api/fieldpi/:id/pins` | Applies pins. 409 if a match is on (repeat with `"force": true`), or someone else changed them |
| `POST /api/fieldpi/:id/restart` | Restarts one service |

The server talks to one Pi at a time, so a Pi that hangs can't use up the threads that answer the
software PLC. Other calls get a 503 meanwhile, and the page repeats them.
