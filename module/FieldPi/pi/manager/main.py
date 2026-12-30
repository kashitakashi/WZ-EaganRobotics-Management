#!/usr/bin/env python3
"""Lets the WZ management server choose what each GPIO pin on this Pi does.

    GET  /api/pins                     pins, choices, service states, last change
    POST /api/pins                     { rev, pins, settings? } check and apply a new pin list
    POST /api/service/<name>/restart   restart ledout, estop or sensorin

Every call needs the key from manager/key in the X-Manager-Key header.

A service runs if it has at least one pin, and is off otherwise. Changing the list stops every
service it touches before any starts, so two services never hold the same pin. If one does not
stay up afterwards, the old list is put back.

    sudo python3 main.py --sync        start and stop services to match pins.json, then exit
"""
import hashlib
import hmac
import json
import os
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

from flask import Flask, jsonify, request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import pinmap

PORT = 8088
KEY_FILE = os.path.join(HERE, "key")
ESTOP_CONFIG = os.path.join(pinmap.ROOT, "estop", "config.json")
SETTLE = 4        # seconds a service has to stay up before a change counts as good

app = Flask(__name__)
busy = threading.Lock()                                  # held while a change is being applied
last = {"state": "idle", "message": "", "warnings": []}  # idle, running, ok or failed


def systemctl(*args):
    return subprocess.run(["systemctl", *args], capture_output=True, text=True, timeout=60)


def main_pid(service):
    """The process id of a running service, or 0."""
    out = dict(line.split("=", 1) for line in
               systemctl("show", service, "-p", "ActiveState", "-p", "MainPID").stdout.splitlines() if "=" in line)
    return int(out.get("MainPID") or 0) if out.get("ActiveState") == "active" else 0


def log_tail(service):
    out = subprocess.run(["journalctl", "-u", service, "-n", "4", "-o", "cat", "--no-pager"],
                         capture_output=True, text=True, timeout=20).stdout.strip()
    return out[-400:]


def read_settings():
    try:
        with open(ESTOP_CONFIG, encoding="utf-8") as f:
            cfg = json.load(f)
        return cfg if isinstance(cfg, dict) else {}
    except (OSError, ValueError):
        return {}


def load_pins():
    try:
        return pinmap.load(), ""
    except pinmap.PinError as e:
        return {}, str(e)


def revision(pins, settings):
    text = json.dumps([{str(k): v for k, v in pins.items()}, settings], sort_keys=True)
    return hashlib.sha256(text.encode()).hexdigest()[:16]


def start_services(pins, names):
    """Turns the named services on or off to match the pins. Returns what went wrong."""
    wanted = [s for s in names if pinmap.of_service(pins, s)]
    for s in names:
        if s not in wanted:
            systemctl("disable", "--now", s)
    problems = []
    for s in wanted:
        systemctl("enable", s)
        res = systemctl("restart", s)
        if res.returncode:
            problems.append(f"{s} did not start: {res.stderr.strip()}")
    if not wanted or problems:
        return problems
    time.sleep(1)
    before = {s: main_pid(s) for s in wanted}
    time.sleep(SETTLE)
    for s in wanted:
        # systemd starts a crashed service again, so a new process id is a crash too
        if not before[s] or main_pid(s) != before[s]:
            problems.append(f"{s} keeps stopping: {log_tail(s)}")
    return problems


def forget_device(settings):
    """Tells the server this Pi has no buttons under this name now. Without this the server
    would count them as pressed for good."""
    url = settings["server"].rstrip("/") + "/api/arena/estop/buttons/remove"
    req = urllib.request.Request(url, json.dumps({"device": settings["device"]}).encode(),
                                 {"Content-Type": "application/json", "X-EStop-Key": settings["key"]})
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    error = ""
    for _ in range(6):
        try:
            opener.open(req, timeout=3).read()
            return ""
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return ""      # the server does not know it, which is what we want
            error = f"HTTP {e.code}"
        except OSError as e:
            error = str(e)
        time.sleep(1)          # the server refuses until the Pi has been silent for 2 seconds
    return (f"The server still expects buttons from '{settings['device']}' and counts them as pressed "
            f"({error}). Press Remove next to it on the E-Stops page.")


def apply(old_pins, old_settings, pins, settings):
    names = [s for s in pinmap.SERVICES
             if pinmap.of_service(old_pins, s) != pinmap.of_service(pins, s)
             or (s == "estop" and settings != old_settings)]
    try:
        for s in names:
            systemctl("stop", s)
        write(pins, settings)
        problems = start_services(pins, names)
        if problems:
            for s in names:
                systemctl("stop", s)
            write(old_pins, old_settings)
            undo = start_services(old_pins, names)
            message = "; ".join(problems) + ". The old pins were put back."
            if undo:
                message += " THEY DO NOT WORK EITHER: " + "; ".join(undo)
            finish("failed", message)
            return
        warnings = []
        had = bool(pinmap.of_service(old_pins, "estop"))
        has = bool(pinmap.of_service(pins, "estop"))
        moved = any(old_settings.get(k) != settings.get(k) for k in ("device", "server"))
        if had and (not has or moved):
            try:
                warning = forget_device(pinmap.check_settings(old_settings))
            except pinmap.PinError:
                warning = ""   # it never had settings that could reach a server
            if warning:
                warnings.append(warning)
        finish("ok", "Applied. Restarted: " + (", ".join(names) or "nothing"), warnings)
    except Exception as e:     # never leave the state at "running"
        app.logger.exception("apply failed")
        finish("failed", f"{type(e).__name__}: {e}. Check the services on this Pi.")
    finally:
        busy.release()


def write(pins, settings):
    if settings:
        pinmap.write_json(ESTOP_CONFIG, settings, 0o600)
    pinmap.save(pins)


def finish(state, message, warnings=()):
    global last
    last = {"state": state, "message": message, "warnings": list(warnings)}
    app.logger.warning("%s: %s %s", state, message, " ".join(warnings))


def error(code, message):
    return jsonify(success=False, error=message), code


@app.before_request
def need_key():
    try:
        with open(KEY_FILE, encoding="utf-8") as f:
            key = f.read().strip()
    except OSError:
        key = ""
    sent = request.headers.get("X-Manager-Key", "")
    if not key or not hmac.compare_digest(key.encode(), sent.encode()):
        return error(401, "Wrong or missing manager key")


@app.get("/api/pins")
def get_pins():
    pins, problem = load_pins()
    settings = read_settings()
    return jsonify(
        success=True, rev=revision(pins, settings), problem=problem,
        pins={str(p): v for p, v in pins.items()},
        header={str(p): h for p, h in pinmap.HEADER.items()},
        uses=[dict(v, id=k, service=k.split(".")[0]) for k, v in pinmap.USES.items()],
        services=[{"name": s, "running": bool(main_pid(s)), "pins": len(pinmap.of_service(pins, s))}
                  for s in pinmap.SERVICES],
        # never the key itself
        settings={"server": settings.get("server", ""), "device": settings.get("device", ""),
                  "hasKey": bool(settings.get("key"))},
        apply=last)


@app.post("/api/pins")
def set_pins():
    global last
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        return error(400, "Send a JSON object")
    try:
        pins = pinmap.check(data.get("pins"))
    except pinmap.PinError as e:
        return error(400, str(e))
    if not busy.acquire(blocking=False):
        return error(409, "This Pi is still applying the last change")
    started = False
    try:
        old_pins, _ = load_pins()
        old_settings = read_settings()
        if data.get("rev") != revision(old_pins, old_settings):
            return error(409, "The pins on this Pi were changed since you loaded them. Reload and try again.")
        settings = dict(old_settings)
        given = data.get("settings")
        if isinstance(given, dict):
            settings.update({k: given[k] for k in ("server", "key", "device") if given.get(k)})
        if pinmap.of_service(pins, "estop") or given:
            try:
                settings = pinmap.check_settings(settings)
            except pinmap.PinError as e:
                return error(400, f"Stop button settings: {e}")
        last = {"state": "running", "message": "Applying", "warnings": []}
        threading.Thread(target=apply, args=(old_pins, old_settings, pins, settings)).start()
        started = True
    finally:
        if not started:
            busy.release()
    return jsonify(success=True), 202


@app.post("/api/service/<name>/restart")
def restart(name):
    if name not in pinmap.SERVICES:
        return error(404, "Unknown service")
    if not pinmap.of_service(load_pins()[0], name):
        return error(409, f"{name} has no pins, so it is off")
    if not busy.acquire(blocking=False):
        return error(409, "This Pi is still applying the last change")
    try:
        res = systemctl("restart", name)
    finally:
        busy.release()
    return jsonify(success=True) if res.returncode == 0 else error(500, res.stderr.strip())


def sync():
    try:
        pins = pinmap.load()
        if pinmap.of_service(pins, "estop"):
            pinmap.check_settings(read_settings())
    except pinmap.PinError as e:
        sys.exit(f"Problem: {e}")
    problems = start_services(pins, pinmap.SERVICES)
    for s in pinmap.SERVICES:
        print(f"{s}: {'running' if main_pid(s) else 'off'}")
    if problems:
        sys.exit("\n".join(problems))


if __name__ == "__main__":
    if "--sync" in sys.argv[1:]:
        sync()
    else:
        app.run(host="0.0.0.0", port=PORT, threaded=True)
