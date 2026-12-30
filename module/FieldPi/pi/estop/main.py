#!/usr/bin/env python3
"""Reads physical stop buttons on a Raspberry Pi and reports them to the WZ management server.

    python3 main.py [config.json]
    python3 main.py --check [config.json]    only checks the config

Wire each button's normally closed (NC) contact between its GPIO pin and ground. The Pi's
pull-up then reads LOW while the button is out, and HIGH when it is pressed, a wire breaks or
a plug falls out, so a wiring fault counts as a press.

The server address, key and this Pi's name are in config.json. Which pin is which button is in
pins.json, see pinmap.py. Both can be set from the management server, through manager/main.py.

Every button is sent several times a second, not only when one changes. The server treats this
Pi's buttons as pressed if it hears nothing for 2 seconds.

Runs as its own service, apart from ledout, so either one can stop or restart without the other.

Needs gpiozero, which comes with Raspberry Pi OS (sudo apt install python3-gpiozero).
"""
import http.client
import json
import logging
import os
import sys
import threading
import time
from urllib.parse import urlsplit

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import pinmap

SEND_EVERY = 0.2       # seconds between reports when nothing changes
SAMPLE_EVERY = 0.005   # seconds between reads of the pins
DEBOUNCE_READS = 4     # equal reads in a row before a change counts (about 20 ms)
HOLD = 1.0             # a press is reported for at least this long, so a quick tap is not missed
HTTP_TIMEOUT = 1.0
PATH = "/api/arena/estop/buttons"

log = logging.getLogger("estop")


class ConfigError(Exception):
    pass


def load_config(path):
    try:
        with open(path, encoding="utf-8") as f:
            cfg = json.load(f)
    except (OSError, ValueError) as e:
        raise ConfigError(f"cannot read {path}: {e}") from None
    try:
        cfg = pinmap.check_settings(cfg)
        pins = pinmap.of_service(pinmap.load(), "estop")
    except pinmap.PinError as e:
        raise ConfigError(e) from None
    if not pins:
        raise ConfigError("no pin is assigned to a stop button")
    cfg["buttons"] = []
    for pin, item in pins.items():
        target, kind = item["use"].split(".")
        cfg["buttons"].append({"pin": pin, "target": target, "type": kind, "normally_closed": not item["normally_open"]})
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
    args = sys.argv[1:]
    check = "--check" in args
    if check:
        args.remove("--check")
    here = os.path.dirname(os.path.abspath(__file__))
    try:
        cfg = load_config(args[0] if args else os.path.join(here, "config.json"))
        if check:
            print("Config is fine")
            return
        run(cfg)
    except ConfigError as e:
        sys.exit(f"Config problem: {e}")
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
