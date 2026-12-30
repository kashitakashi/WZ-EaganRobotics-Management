#!/usr/bin/env python3
"""Reads physical stop buttons on a Raspberry Pi and reports them to the WZ management server.

    python3 estop_buttons.py [config.json]

Wire each button's normally closed (NC) contact between its GPIO pin and ground. The Pi's
pull-up then reads LOW while the button is out, and HIGH when it is pressed, a wire breaks or
a plug falls out, so a wiring fault counts as a press.

Every button is sent several times a second, not only when one changes. The server treats this
Pi's buttons as pressed if it hears nothing for 2 seconds.

Needs gpiozero, which comes with Raspberry Pi OS (sudo apt install python3-gpiozero).
"""
import http.client
import json
import logging
import os
import re
import sys
import threading
import time
from urllib.parse import urlsplit

SEND_EVERY = 0.2       # seconds between reports when nothing changes
SAMPLE_EVERY = 0.005   # seconds between reads of the pins
DEBOUNCE_READS = 4     # equal reads in a row before a change counts (about 20 ms)
HOLD = 1.0             # a press is reported for at least this long, so a quick tap is not missed
HTTP_TIMEOUT = 1.0
PATH = "/api/arena/estop/buttons"
TARGETS = ("R1", "R2", "R3", "B1", "B2", "B3", "field")

log = logging.getLogger("estop")


class ConfigError(Exception):
    pass


def load_config(path):
    try:
        with open(path, encoding="utf-8") as f:
            cfg = json.load(f)
    except (OSError, ValueError) as e:
        raise ConfigError(f"cannot read {path}: {e}") from None
    if not isinstance(cfg, dict):
        raise ConfigError("the config must be a JSON object")
    url = urlsplit(str(cfg.get("server", "")))
    if url.scheme != "http" or not url.hostname:
        raise ConfigError('"server" must look like http://172.16.20.6')
    if not cfg.get("key") or " " in str(cfg["key"]):
        raise ConfigError('"key" must be the key from data/estop.json on the server')
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,32}", str(cfg.get("device", ""))):
        raise ConfigError('"device" must be 1 to 32 letters, digits, - or _')
    buttons = cfg.get("buttons")
    if not isinstance(buttons, list) or not buttons:
        raise ConfigError('"buttons" is empty')
    pins = set()
    for b in buttons:
        if not isinstance(b, dict):
            raise ConfigError(f"button {b}: must be an object")
        if type(b.get("pin")) is not int or not 4 <= b["pin"] <= 27:
            raise ConfigError(f"button {b}: pin must be a GPIO number from 4 to 27")
        if b["pin"] in pins:
            raise ConfigError(f"GPIO {b['pin']} is used twice")
        pins.add(b["pin"])
        if b.get("target") not in TARGETS:
            raise ConfigError(f"button {b}: target must be one of {', '.join(TARGETS)}")
        if b.get("type") not in (("estop",) if b["target"] == "field" else ("estop", "astop")):
            raise ConfigError(f"button {b}: type must be estop or astop (field has only estop)")
        if type(b.setdefault("normally_closed", True)) is not bool:
            raise ConfigError(f"button {b}: normally_closed must be true or false")
    return cfg


class Button:
    """One button: debounces it and stretches short presses to HOLD seconds."""

    def __init__(self, cfg):
        from gpiozero import DigitalInputDevice
        self.target, self.type = cfg["target"], cfg["type"]
        self.name = f"{self.target} {self.type} (GPIO {cfg['pin']})"
        self.nc = cfg["normally_closed"]
        # With pull_up, value is 1 when the pin is connected to ground.
        self.dev = DigitalInputDevice(cfg["pin"], pull_up=True)
        self.down = self.read()
        self.count = 0
        self.hold_until = time.monotonic() + HOLD if self.down else 0.0

    def read(self):
        grounded = bool(self.dev.value)
        return grounded != self.nc

    def sample(self, now):
        """Reads the pin once. Returns True if the debounced state changed."""
        if self.read() == self.down:
            self.count = 0
            return False
        self.count += 1
        if self.count < DEBOUNCE_READS:
            return False
        self.count = 0
        self.down = not self.down
        if self.down:
            self.hold_until = now + HOLD
        log.info("%s %s", self.name, "PRESSED" if self.down else "released")
        return True

    def pressed(self, now):
        return self.down or now < self.hold_until


class Reader(threading.Thread):
    """Reads the pins on its own thread, so a slow network never delays or misses a press."""

    def __init__(self, buttons):
        super().__init__(daemon=True)
        self.buttons = buttons
        self.changed = threading.Event()
        self.last = time.monotonic()

    def run(self):
        while True:
            now = time.monotonic()
            # a list, not a generator, so any() cannot skip sampling a button
            if any([b.sample(now) for b in self.buttons]):
                self.changed.set()
            self.last = now
            time.sleep(SAMPLE_EVERY)


class Sender:
    def __init__(self, cfg):
        url = urlsplit(cfg["server"])
        self.conn = http.client.HTTPConnection(url.hostname, url.port or 80, timeout=HTTP_TIMEOUT)
        self.headers = {"Content-Type": "application/json", "X-EStop-Key": str(cfg["key"])}
        self.device = cfg["device"]
        self.ok = None

    def send(self, buttons):
        now = time.monotonic()
        body = json.dumps({"device": self.device, "buttons": [
            {"target": b.target, "type": b.type, "pressed": b.pressed(now)} for b in buttons]})
        try:
            self.conn.request("POST", PATH, body, self.headers)
            res = self.conn.getresponse()
            text = res.read()
            error = None
            if res.status == 401:
                error = "the server refused the key"
            elif res.status != 200:
                error = f"HTTP {res.status} {text[:200].decode(errors='replace')}"
        except (OSError, http.client.HTTPException) as e:
            self.conn.close()   # the next request opens a new connection
            error = str(e) or type(e).__name__
        if error and self.ok is not False:
            log.error("NOT reaching the management server: %s", error)
        elif not error and not self.ok:
            log.info("Reporting to the management server")
        self.ok = not error


def run(cfg, stop=None):
    buttons = [Button(b) for b in cfg["buttons"]]
    for b in buttons:
        log.info("%s is %s", b.name, "PRESSED" if b.down else "out")
    reader = Reader(buttons)
    reader.start()
    sender = Sender(cfg)
    while not (stop and stop.is_set()):
        # Never keep reporting old readings. Exiting makes the server count them as pressed.
        if not reader.is_alive() or time.monotonic() - reader.last > 1:
            raise RuntimeError("the pins are no longer being read")
        reader.changed.clear()
        sender.send(buttons)
        # sends straight away on a change; after a failure, waits so it does not spin
        if sender.ok:
            reader.changed.wait(SEND_EVERY)
        else:
            time.sleep(SEND_EVERY)


def main():
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    here = os.path.dirname(os.path.abspath(__file__))
    try:
        run(load_config(sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, "config.json")))
    except ConfigError as e:
        sys.exit(f"Config problem: {e}")
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
