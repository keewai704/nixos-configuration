import json
import os
import subprocess
import sys
import time

from evdev import UInput, ecodes

GAME_CLASS = os.environ.get("LUMINE2_WINDOW_CLASS") or "steam_proton"
GAME_EXE = os.environ.get("LUMINE2_EXE") or r"GenshinImpact\.exe"
SCREEN_ARGS = os.environ.get(
    "LUMINE2_SCREEN_ARGS",
    "-screen-fullscreen 0 -popupwindow -screen-width 1920 -screen-height 1080",
)
LAUNCH_CMD = os.environ.get("LUMINE2_LAUNCH_CMD") or (
    f"env GENSHIN_SCREEN_ARGS='{SCREEN_ARGS}' anime-game-launcher --run-game"
)
# Genshin shows a "click to start" title screen; Steam games usually do not.
TITLE_CLICK_PERIOD = int(os.environ.get("LUMINE2_TITLE_CLICK_PERIOD") or 240)
CLICK_INTERVAL = 20
WINDOW_TIMEOUT = 600
EXIT_TIMEOUT = 90


def shojiwm(method, **params):
    output = subprocess.run(
        ["shojiwm-ipc", method, json.dumps(params)],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    return json.loads(output)


def game_window():
    for window in shojiwm("citrus.windows"):
        if window["appId"] == GAME_CLASS:
            return window
    return None


def game_running():
    return (
        subprocess.run(
            ["pgrep", "-f", GAME_EXE], check=False, capture_output=True
        ).returncode
        == 0
    )


def wait_for_window():
    deadline = time.monotonic() + WINDOW_TIMEOUT
    while time.monotonic() < deadline:
        window = game_window()
        if window:
            return window
        time.sleep(3)
    sys.exit("the game window did not appear")


def click_through_title(device):
    deadline = time.monotonic() + TITLE_CLICK_PERIOD
    while time.monotonic() < deadline:
        time.sleep(CLICK_INTERVAL)
        window = game_window()
        if not window:
            continue
        rect = window["rect"]
        shojiwm("citrus.focus", id=window["id"])
        shojiwm(
            "citrus.pointer",
            x=rect["x"] + rect["width"] // 2,
            y=rect["y"] + rect["height"] * 3 // 4,
        )
        for value in (1, 0):
            device.write(ecodes.EV_KEY, ecodes.BTN_LEFT, value)
            device.syn()
            time.sleep(0.08)


def start():
    if not game_window():
        subprocess.run(
            ["systemd-run", "--user", "--collect", "--quiet", "sh", "-c", LAUNCH_CMD],
            check=True,
        )
        wait_for_window()
    if TITLE_CLICK_PERIOD <= 0:
        return
    with UInput(
        {ecodes.EV_KEY: [ecodes.BTN_LEFT], ecodes.EV_REL: [ecodes.REL_X, ecodes.REL_Y]},
        name="lumine2-start",
    ) as device:
        click_through_title(device)


def stop():
    window = game_window()
    if window:
        shojiwm("citrus.close", id=window["id"])
    deadline = time.monotonic() + EXIT_TIMEOUT
    while game_running() and time.monotonic() < deadline:
        time.sleep(2)


if __name__ == "__main__":
    {"start": start, "stop": stop}[sys.argv[1]]()
