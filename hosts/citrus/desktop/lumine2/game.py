import json
import subprocess
import sys
import time

from evdev import UInput, ecodes

GAME_CLASS = "steam_proton"
SCREEN_ARGS = "-screen-fullscreen 0 -popupwindow -screen-width 1920 -screen-height 1080"
WINDOW_TIMEOUT = 600
CLICK_INTERVAL = 20
CLICK_PERIOD = 240
EXIT_TIMEOUT = 90


def hyprctl(*args):
    return subprocess.run(
        ["hyprctl", *args], check=True, capture_output=True, text=True
    ).stdout


def game_window():
    for client in json.loads(hyprctl("clients", "-j")):
        if client["class"] == GAME_CLASS and client["mapped"]:
            return client
    return None


def game_running():
    return (
        subprocess.run(
            ["pgrep", "-f", r"GenshinImpact\.exe"], check=False, capture_output=True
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
    deadline = time.monotonic() + CLICK_PERIOD
    while time.monotonic() < deadline:
        time.sleep(CLICK_INTERVAL)
        window = game_window()
        if not window:
            continue
        (x, y), (width, height) = window["at"], window["size"]
        hyprctl(
            "dispatch", f'hl.dsp.focus({{ window = "address:{window["address"]}" }})'
        )
        hyprctl(
            "dispatch",
            f"hl.dsp.cursor.move({{ x = {x + width // 2}, y = {y + height * 3 // 4} }})",
        )
        for value in (1, 0):
            device.write(ecodes.EV_KEY, ecodes.BTN_LEFT, value)
            device.syn()
            time.sleep(0.08)


def start():
    if not game_window():
        command = (
            f"env GENSHIN_SCREEN_ARGS='{SCREEN_ARGS}' anime-game-launcher --run-game"
        )
        hyprctl("dispatch", f'hl.dsp.exec_cmd("{command}")')
        wait_for_window()
    with UInput(
        {ecodes.EV_KEY: [ecodes.BTN_LEFT], ecodes.EV_REL: [ecodes.REL_X, ecodes.REL_Y]},
        name="lumine2-start",
    ) as device:
        click_through_title(device)


def stop():
    window = game_window()
    if window:
        hyprctl(
            "dispatch",
            f'hl.dsp.window.close({{ window = "address:{window["address"]}" }})',
        )
    deadline = time.monotonic() + EXIT_TIMEOUT
    while game_running() and time.monotonic() < deadline:
        time.sleep(2)


if __name__ == "__main__":
    {"start": start, "stop": stop}[sys.argv[1]]()
