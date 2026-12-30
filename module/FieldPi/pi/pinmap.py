"""The one list of which GPIO pin does what on this Pi, shared by every service in this repo.

It is kept in pins.json (made by install-services.sh, changed by manager/main.py):

    { "5": {"use": "ledout.relay_1"}, "17": {"use": "estop.R1.estop"} }

One file means a pin can never belong to two services.
"""
import json
import os
import re
from urllib.parse import urlsplit

ROOT = os.path.dirname(os.path.abspath(__file__))
PINS_FILE = os.path.join(ROOT, "pins.json")

# GPIO number -> position on the 40 pin header. GPIO 0 to 3 are left out: they belong to the HAT
# EEPROM and to I2C, and have fixed pull-ups.
HEADER = {4: 7, 5: 29, 6: 31, 7: 26, 8: 24, 9: 21, 10: 19, 11: 23, 12: 32, 13: 33, 14: 8, 15: 10,
          16: 36, 17: 11, 18: 12, 19: 35, 20: 38, 21: 40, 22: 15, 23: 16, 24: 18, 25: 22, 26: 37, 27: 13}

SERVICES = ("ledout", "estop", "sensorin")
STATIONS = {"R1": "Red 1", "R2": "Red 2", "R3": "Red 3", "B1": "Blue 1", "B2": "Blue 2", "B3": "Blue 3"}


def _uses():
    uses = {}
    for n in range(1, 9):
        uses[f"ledout.relay_{n}"] = {"label": f"Relay {n}", "output": True, "many": False}
    uses["ledout.status"] = {"label": "Status LED", "output": True, "many": False}
    for s, name in STATIONS.items():
        uses[f"estop.{s}.estop"] = {"label": f"{name} E-stop", "output": False, "many": True}
        uses[f"estop.{s}.astop"] = {"label": f"{name} A-stop", "output": False, "many": True}
    uses["estop.field.estop"] = {"label": "Field E-stop", "output": False, "many": True}
    for a in ("red", "blue"):
        uses[f"sensorin.{a}"] = {"label": f"{a.capitalize()} score sensor", "output": False, "many": True}
    return uses


USES = _uses()

# The pins these programs used before pins.json: the relay HAT, and the score sensors.
LAYOUTS = {
    "lights": {5: "ledout.relay_1", 6: "ledout.relay_2", 13: "ledout.relay_3", 16: "ledout.relay_4",
               19: "ledout.relay_5", 20: "ledout.relay_6", 21: "ledout.relay_7", 26: "ledout.relay_8",
               12: "ledout.status"},
    "sensors": {25: "sensorin.blue", 24: "sensorin.blue", 23: "sensorin.blue", 18: "sensorin.blue",
                12: "sensorin.red", 16: "sensorin.red", 20: "sensorin.red", 7: "sensorin.red"},
    "empty": {},
}


class PinError(Exception):
    pass


def check(pins):
    """Returns a clean copy with int keys, or raises PinError."""
    if not isinstance(pins, dict):
        raise PinError("pins must be an object")
    clean, single = {}, {}
    for key, item in pins.items():
        try:
            pin = int(key)
        except (TypeError, ValueError):
            pin = None
        if pin not in HEADER or pin in clean:
            raise PinError(f"{key} is not a GPIO number from 4 to 27, or is listed twice")
        if not isinstance(item, dict) or item.get("use") not in USES:
            raise PinError(f"GPIO {pin}: unknown use")
        use = item["use"]
        if not USES[use]["many"]:
            if use in single:
                raise PinError(f"{USES[use]['label']} is on GPIO {single[use]} and GPIO {pin}")
            single[use] = pin
        clean[pin] = {"use": use}
        if use.startswith("estop."):
            no = item.get("normally_open", False)
            if type(no) is not bool:
                raise PinError(f"GPIO {pin}: normally_open must be true or false")
            clean[pin]["normally_open"] = no
    return dict(sorted(clean.items()))


def check_settings(cfg):
    """Checks the stop button settings in estop/config.json."""
    if not isinstance(cfg, dict):
        raise PinError("the settings must be an object")
    try:
        url = urlsplit(str(cfg.get("server", "")))
        good = url.scheme == "http" and url.hostname and url.path in ("", "/") and (url.port or 80)
    except ValueError:
        good = False
    if not good:
        raise PinError('"server" must look like http://172.16.20.6')
    if not re.fullmatch(r"[!-~]+", str(cfg.get("key") or "")):
        raise PinError('"key" must be the key from data/estop.json on the server')
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,32}", str(cfg.get("device", ""))):
        raise PinError('"device" must be 1 to 32 letters, digits, - or _')
    return {k: str(cfg[k]) for k in ("server", "key", "device")}


def load():
    try:
        with open(PINS_FILE, encoding="utf-8") as f:
            return check(json.load(f))
    except (OSError, ValueError) as e:
        raise PinError(f"cannot read {PINS_FILE}: {e}") from None


def save(pins):
    write_json(PINS_FILE, {str(p): v for p, v in check(pins).items()}, 0o644)


def write_json(path, data, mode):
    """Writes to a temporary file first, so a power cut cannot leave half a file."""
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=4)
        f.write("\n")
        f.flush()
        os.fsync(f.fileno())
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def of_service(pins, service):
    """The pins of one service, with "use" shortened to the part after the service name."""
    return {p: dict(v, use=v["use"].split(".", 1)[1]) for p, v in pins.items() if v["use"].startswith(service + ".")}
