import json
import os
import shutil
import socket
import subprocess
import threading
import time
from pathlib import Path

import cv2
import numpy as np
import psutil

STOP_FLAG = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "lumine2-stop"
WINDOW_CLASS = os.environ.get("LUMINE2_WINDOW_CLASS") or "steam_proton"
CAPTURE_INTERVAL = 0.1
FOCUS_PAUSE_SECONDS = 1800
ASPECT = 16 / 9


def _geometry(window):
    return tuple(round(window["rect"][key]) for key in ("x", "y", "width", "height"))


class ShojiWM:
    def __init__(self):
        display = os.environ.get("WAYLAND_DISPLAY")
        if not display:
            raise SystemExit("Run lumine2-client inside the ShojiWM session.")
        self.path = str(Path(os.environ["XDG_RUNTIME_DIR"]) / f"shojiwm-{display}.sock")

    def request(self, method, params=None):
        with socket.socket(socket.AF_UNIX) as connection:
            connection.settimeout(10)
            connection.connect(self.path)
            connection.sendall(json.dumps({"id": 1, "method": method, "params": params}).encode() + b"\n")
            for line in connection.makefile(encoding="utf-8"):
                answer = json.loads(line)
                if answer.get("id") != 1:
                    continue
                if "error" in answer:
                    raise RuntimeError(answer["error"])
                return answer.get("result")
        raise RuntimeError("ShojiWM closed the connection")

    def windows(self):
        return self.request("citrus.windows")

    def window(self, window_id):
        return next((window for window in self.windows() if window["id"] == window_id), None)

    def active(self):
        return next((window["id"] for window in self.windows() if window["focused"]), 0)

    def title(self, window_id):
        return (self.window(window_id) or {}).get("title", "")

    def focus(self, window_id):
        self.request("citrus.focus", {"id": window_id})

    def center_pointer(self, window_id):
        window = self.window(window_id)
        if window:
            x, y, width, height = _geometry(window)
            self.request("citrus.pointer", {"x": x + width // 2, "y": y + height // 2})


shojiwm = None


def _crop(frame):
    height, width = frame.shape[:2]
    if width > height * ASPECT + 1:
        target = round(height * ASPECT)
        left = (width - target) // 2
        return frame[:, left:left + target]
    if height > width / ASPECT + 1:
        target = round(width / ASPECT)
        top = (height - target) // 2
        return frame[top:top + target]
    return frame


class Capture:
    def __init__(self, window, store_frame, capture_failed, capture_closed):
        self.window = window
        self.store_frame = store_frame
        self.capture_failed = capture_failed
        self.capture_closed = capture_closed
        self.aspect_reported = False
        self.stopped = threading.Event()
        threading.Thread(target=self.run, name="lumine2-capture", daemon=True).start()

    def stop(self):
        self.stopped.set()

    def set_window(self, window):
        self.window = window

    def run(self):
        try:
            while not self.stopped.is_set():
                started = time.monotonic()
                window = shojiwm.window(self.window or shojiwm.active())
                if window:
                    self.capture(window, started)
                self.stopped.wait(max(0, CAPTURE_INTERVAL - (time.monotonic() - started)))
        except Exception as exc:
            self.capture_failed(exc)
        finally:
            self.capture_closed()

    def capture(self, window, started):
        x, y, width, height = _geometry(window)
        image = subprocess.run(
            ["grim", "-c", "-t", "ppm", "-g", f"{x},{y} {width}x{height}", "-"],
            check=True, capture_output=True).stdout
        frame = cv2.imdecode(np.frombuffer(image, np.uint8), cv2.IMREAD_COLOR)
        if frame is None:
            raise RuntimeError("grim returned an unreadable frame")
        if self.window and not self.aspect_reported and abs(width / height - ASPECT) > 0.01:
            self.aspect_reported = True
            print(f"Game window is {width}x{height}; cropping the centre to 16:9. "
                  "Set the game to 1920x1080 so the HUD stays in view.", flush=True)
        self.store_frame(_crop(frame), captured_monotonic=started)


def _install_desktop():
    from lumine2_client.env import linux_desktop

    captures = []

    def start_capture(monitor_index, *, window=None, store_frame, capture_failed,
                      capture_closed, stop_event=None):
        captures[:] = [Capture(window, store_frame, capture_failed, capture_closed)]
        return captures[0]

    def set_capture_window(window):
        for capture in captures:
            capture.set_window(window)

    def find_game_windows(process_name):
        name = process_name.casefold()
        pids = [process.pid for process in psutil.process_iter(["name", "cmdline"])
                if linux_desktop.process_matches(process.info["name"], process.info["cmdline"], name)]
        windows = shojiwm.windows()
        matches = ([window for window in windows if window["pid"] in pids]
                   or [window for window in windows if window["appId"].casefold() == name]
                   or [window for window in windows if pids and window["appId"] == WINDOW_CLASS])
        matches.sort(key=lambda window: window["rect"]["width"] * window["rect"]["height"], reverse=True)
        return [(window["pid"] or next(iter(pids), 0), window["id"]) for window in matches]

    def foreground_game_window():
        window = shojiwm.window(shojiwm.active())
        if not window:
            raise RuntimeError("No window is focused; switch to the game during the countdown.")
        return window["id"], window["pid"]

    vars(linux_desktop).update(
        start_capture=start_capture,
        set_capture_window=set_capture_window,
        find_game_windows=find_game_windows,
        foreground_game_window=foreground_game_window,
        foreground_window=shojiwm.active,
        window_exists=lambda window: shojiwm.window(window) is not None,
        window_title=shojiwm.title,
        activate_window=shojiwm.focus,
        confine_pointer=lambda window: False,
        center_pointer=shojiwm.center_pointer,
    )


def _environment():
    from lumine2_client.env.game_env import GeneralGameEnv

    class ShojiWMGameEnv(GeneralGameEnv):
        def _assert_game_focus(self):
            self._check_stop()
            if not self.game_hwnd:
                return False
            if not shojiwm.window(self.game_hwnd):
                raise RuntimeError("The selected game window has closed")
            if shojiwm.active() == self.game_hwnd:
                return False
            held_keys = self.active_keys.copy()
            started = time.monotonic()
            while True:
                self._execute_no_op_action()
                print("Game lost focus; input paused until the game is focused again. "
                      "(Super+F12 stops)", flush=True)
                if not self._wait_for_game_focus(FOCUS_PAUSE_SECONDS):
                    raise RuntimeError(
                        f"Game focus was lost for {FOCUS_PAUSE_SECONDS} seconds; aborting input")
                for key in held_keys:
                    self._check_stop()
                    if (not shojiwm.window(self.game_hwnd) or
                            shojiwm.active() != self.game_hwnd):
                        break
                    self.active_keys.add(key)
                    self._set_key(key, True)
                else:
                    break
            self._focus_wait_seconds += time.monotonic() - started
            print("Game focus restored; resuming.", flush=True)
            return True

    return ShojiWMGameEnv


def _stop_controller():
    from lumine2_client.env.stop_hotkey import StopController

    class FlagStopController(StopController):
        def __enter__(self):
            STOP_FLAG.unlink(missing_ok=True)

            def watch():
                while not self.closed.wait(0.01):
                    if STOP_FLAG.exists():
                        STOP_FLAG.unlink(missing_ok=True)
                        self.event.set()
                        return

            self.thread = threading.Thread(target=watch, name="general-game-stop", daemon=True)
            self.thread.start()
            return self

    return FlagStopController


def main(argv=None):
    global shojiwm
    shojiwm = ShojiWM()
    _install_desktop()
    home = Path(os.environ.get("LUMINE2_HOME", Path.home() / ".local/share/lumine2")) / "client"
    home.mkdir(parents=True, exist_ok=True)
    config = home / "config.json"
    if not config.exists():
        shutil.copyfile(Path(os.environ["LUMINE2_DEFAULT_CONFIG"]), config)
        config.chmod(0o644)
    os.chdir(home)

    from lumine2_client import cli, textlog
    from lumine2_client.env import game_env
    from lumine2_client.run import run_loop

    game_env.GeneralGameEnv = _environment()
    cli.StopController = _stop_controller()
    textlog.install()
    cli.run_evaluation(run_loop, argv)


if __name__ == "__main__":
    main()
