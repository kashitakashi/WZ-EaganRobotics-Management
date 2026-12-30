"""A program to control BEVRLink Relay 8 HAT via a simple API

Exposes a single endpoint: / set / <relay (int, 1 to 8)> / <state (on|off|blink)>
Example: /set/1/on

The relay number should be between 1 and 8, and the state should be either
"on", "off", or "blink". It will be mapped to the relevant GPIO pin.

Which GPIO pin each relay uses is in pins.json, see pinmap.py. A relay without a pin still
accepts commands and keeps its state, but drives nothing.
"""

import atexit
import os
import signal
import sys
import threading
import time

import RPi.GPIO as GPIO
import requests
from flask import Flask

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import pinmap

PING_URL = "http://172.16.20.6/api/arena/stack/home"

# GPIO output mode
GPIO.setmode(GPIO.BCM)

# Pin Aliases:
pin_alias = {
    "ds_1": 1,
    "ds_2": 2,
    "ds_3": 3,
    "stack_red": 1,
    "stack_blue": 2,
    "stack_yellow": 3,
    "stack_white": 4,
    "stack_green": 5,
    "hub_red": 7,
    "hub_blue": 8,
}

# Map relay numbers to GPIO pins
my_pins = pinmap.of_service(pinmap.load(), "ledout")
pin_mapping = {int(v["use"][len("relay_"):]): pin for pin, v in my_pins.items() if v["use"] != "status"}
status_pin = next((pin for pin, v in my_pins.items() if v["use"] == "status"), None)

# Let go of the pins on the way out, so a pin that moves to another service is not left driven
atexit.register(GPIO.cleanup)
signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))

# Set pins as output
for pin in my_pins:
    GPIO.setup(pin, GPIO.OUT)
    GPIO.output(pin, GPIO.LOW)

pin_states = {relay: "off" for relay in range(1, 9)}


def drive(relay, level):
    if relay in pin_mapping:
        GPIO.output(pin_mapping[relay], level)


def status_led(level):
    if status_pin is not None:
        GPIO.output(status_pin, level)

# Dictionary to track which relays should blink
blink_states = {relay: False for relay in pin_states}
blink_lock = threading.Lock()

def blink_thread():
    """Single thread that handles blinking for all relays"""
    blink_phase = False
    while True:
        time.sleep(0.5)
        blink_phase = not blink_phase

        with blink_lock:
            for relay, should_blink in blink_states.items():
                if should_blink:
                    drive(relay, GPIO.HIGH if blink_phase else GPIO.LOW)

# Create Flask app and endpoint
app = Flask(__name__)

@app.post("/set/<int:relay>/<string:state>")
def set_pin(relay: int, state: str):
    # Make sure that the inputs are valid
    if relay not in pin_states or state not in ["on", "off", "blink"]:
        return "Invalid relay or state", 400

    with blink_lock:
        pin_states[relay] = state

        if state == "blink":
            blink_states[relay] = True
        else:
            blink_states[relay] = False
            # Convert state to GPIO.HIGH or GPIO.LOW
            pin_state = GPIO.HIGH if state == "on" else GPIO.LOW
            # Drive the pin
            drive(relay, pin_state)

    return "OK"


@app.post("/set/<string:relay>/<string:state>")
def set_pin_alias(relay: str, state: str):
    if relay not in pin_alias:
        return "Invalid relay alias", 400

    return set_pin(pin_alias[relay], state)


@app.get("/state")
def get_state():
    pin_mappings = {
        name: pin_states[this_pin] for name, this_pin in pin_alias.items()
    }

    return {
        "pins": pin_states,
        "mappings": pin_mappings
    }

if __name__ == "__main__":
    # Set the status LED to high when app starts
    status_led(GPIO.HIGH)

    # Start the blink thread
    blink_worker = threading.Thread(target=blink_thread)
    blink_worker.daemon = True
    blink_worker.start()

    # ping host server on startup
    try:
        requests.get(PING_URL, timeout=5)
    except Exception:
        print("failed to ping server")
    
    app.run(host="0.0.0.0", port=80)
