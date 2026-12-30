import os
import signal
import sys

import requests
import RPi.GPIO as GPIO

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import pinmap

# The URL to post when a new score is recieved
# It will post this url, with "/(red|blue)/(# of points)" appended
POST_URL = "http://172.16.20.6/api/arena/points"

DEBOUNCE_TIME = 20

# Which GPIO pin each sensor uses is in pins.json, see pinmap.py

# Cleanup handler
def signal_handler(sig, frame):
    GPIO.cleanup()
    sys.exit(0)

def send_score(alliance):
    print("Sending 1 point for " + alliance)
    r = requests.post(POST_URL + f"/{alliance}/1")
    print("Request sent with status " + str(r.status_code))

# Callbacks for sensors
def callback_red(channel):
    print("event on pin " + str(channel))
    send_score("red")

def callback_blue(channel):
    print("event on pin " + str(channel))
    send_score("blue")

if __name__ == '__main__':
    GPIO.setmode(GPIO.BCM)
    callbacks = {"red": callback_red, "blue": callback_blue}
    for pin, item in pinmap.of_service(pinmap.load(), "sensorin").items():
        GPIO.setup(pin, GPIO.IN, pull_up_down=GPIO.PUD_UP)
        GPIO.add_event_detect(pin, GPIO.RISING, callback=callbacks[item["use"]], bouncetime=DEBOUNCE_TIME)

    signal.signal(signal.SIGINT, signal_handler)
    signal.signal(signal.SIGTERM, signal_handler)
    print("Sensor monitoring started. Press Ctrl+C to exit.")
    signal.pause()
