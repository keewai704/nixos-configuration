import json
import os
import shutil
import socket
import subprocess
import sys
import threading
import time
import types
from pathlib import Path

import cv2
import gymnasium as gym
import numpy as np
from evdev import UInput, ecodes

KEYS = {
    **{str(digit): getattr(ecodes, f"KEY_{digit}") for digit in range(10)},
    **{letter: getattr(ecodes, f"KEY_{letter.upper()}") for letter in "abcdefghijklmnopqrstuvwxyz"},
    **{f"f{number}": getattr(ecodes, f"KEY_F{number}") for number in range(1, 13)},
    "capslock": ecodes.KEY_CAPSLOCK,
    "esc": ecodes.KEY_ESC,
    "alt": ecodes.KEY_LEFTALT,
    "ctrl": ecodes.KEY_LEFTCTRL,
    "shift": ecodes.KEY_LEFTSHIFT,
    "altright": ecodes.KEY_RIGHTALT,
    "ctrlright": ecodes.KEY_RIGHTCTRL,
    "shiftright": ecodes.KEY_RIGHTSHIFT,
    "space": ecodes.KEY_SPACE,
    "tab": ecodes.KEY_TAB,
    "backspace": ecodes.KEY_BACKSPACE,
    "enter": ecodes.KEY_ENTER,
    "printscreen": ecodes.KEY_SYSRQ,
    "insert": ecodes.KEY_INSERT,
    "delete": ecodes.KEY_DELETE,
    "pageup": ecodes.KEY_PAGEUP,
    "pagedown": ecodes.KEY_PAGEDOWN,
    "end": ecodes.KEY_END,
    "home": ecodes.KEY_HOME,
    "left": ecodes.KEY_LEFT,
    "up": ecodes.KEY_UP,
    "right": ecodes.KEY_RIGHT,
    "down": ecodes.KEY_DOWN,
    ";": ecodes.KEY_SEMICOLON,
    "=": ecodes.KEY_EQUAL,
    ",": ecodes.KEY_COMMA,
    "-": ecodes.KEY_MINUS,
    ".": ecodes.KEY_DOT,
    "/": ecodes.KEY_SLASH,
    "`": ecodes.KEY_GRAVE,
    "[": ecodes.KEY_LEFTBRACE,
    "\\": ecodes.KEY_BACKSLASH,
    "]": ecodes.KEY_RIGHTBRACE,
    "'": ecodes.KEY_APOSTROPHE,
}
BUTTONS = {"left": ecodes.BTN_LEFT, "middle": ecodes.BTN_MIDDLE, "right": ecodes.BTN_RIGHT}
STOP_FLAG = Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "lumine2-stop"
CAPTURE_INTERVAL = 0.1
FOCUS_PAUSE_SECONDS = 1800
ASPECT = 16 / 9

_keyboard = None
_mouse = None


def open_devices():
    global _keyboard, _mouse
    try:
        _keyboard = UInput({ecodes.EV_KEY: sorted(set(KEYS.values()))}, name="lumine2-keyboard")
        _mouse = UInput({ecodes.EV_KEY: list(BUTTONS.values()),
                         ecodes.EV_REL: [ecodes.REL_X, ecodes.REL_Y, ecodes.REL_WHEEL]},
                        name="lumine2-mouse")
    except PermissionError as exc:
        raise SystemExit(f"Cannot open /dev/uinput ({exc}); log in again so the uinput group applies.")
    time.sleep(1)


def _emit(device, events):
    for event_type, code, value in events:
        device.write(event_type, code, value)
    device.syn()
    return True


def set_key(key, pressed):
    code = KEYS.get(key)
    if code is None:
        return False
    return _emit(_keyboard, [(ecodes.EV_KEY, code, int(pressed))])


def set_mouse_button(button, pressed):
    return _emit(_mouse, [(ecodes.EV_KEY, BUTTONS[button], int(pressed))])


def move_mouse(dx, dy):
    return _emit(_mouse, [(ecodes.EV_REL, ecodes.REL_X, dx), (ecodes.EV_REL, ecodes.REL_Y, dy)])


def scroll(clicks):
    return _emit(_mouse, [(ecodes.EV_REL, ecodes.REL_WHEEL, clicks)])


class Hyprland:
    def __init__(self):
        signature = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
        if not signature:
            raise SystemExit("Run lumine2-client inside the Hyprland session.")
        self.path = str(Path(os.environ["XDG_RUNTIME_DIR"]) / "hypr" / signature / ".socket.sock")

    def request(self, command):
        with socket.socket(socket.AF_UNIX) as connection:
            connection.connect(self.path)
            connection.sendall(command.encode())
            chunks = []
            while chunk := connection.recv(65536):
                chunks.append(chunk)
        return b"".join(chunks).decode()

    def query(self, command):
        return json.loads(self.request(f"j/{command}"))

    def clients(self):
        return self.query("clients")

    def window(self, address):
        return next((client for client in self.clients()
                     if int(client["address"], 16) == address and client["mapped"]), None)

    def active(self):
        address = self.query("activewindow").get("address")
        return int(address, 16) if address else 0

    def focus(self, address):
        self.request(f'dispatch hl.dsp.focus({{ window = "address:{address:#x}" }})')

    def caps_lock(self):
        return any(keyboard.get("main") and keyboard.get("capsLock")
                   for keyboard in self.query("devices")["keyboards"])


hyprland = None


def _install_shims():
    win32gui = types.ModuleType("win32gui")
    win32gui.IsWindow = lambda hwnd: hyprland.window(hwnd) is not None
    win32gui.GetForegroundWindow = lambda: hyprland.active()
    win32gui.SetForegroundWindow = lambda hwnd: hyprland.focus(hwnd)
    win32gui.IsIconic = lambda hwnd: False
    win32gui.ShowWindow = lambda hwnd, command: None
    win32gui.GetWindowText = lambda hwnd: (hyprland.window(hwnd) or {}).get("title", "")
    win32con = types.ModuleType("win32con")
    win32con.SW_RESTORE = 9
    pywintypes = types.ModuleType("pywintypes")
    pywintypes.error = OSError
    sys.modules.update({"win32gui": win32gui, "win32con": win32con, "pywintypes": pywintypes,
                        "lumine2_client.env.windows_input": sys.modules[__name__]})


def _executable(pid):
    try:
        argv0 = Path(f"/proc/{pid}/cmdline").read_bytes().split(b"\0", 1)[0].decode(errors="replace")
    except OSError:
        return ""
    return argv0.replace("\\", "/").rsplit("/", 1)[-1]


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


def _environment():
    from lumine2_client.env.game_env import GeneralGameEnv

    class LinuxGameEnv(GeneralGameEnv):
        def _init_capture(self):
            stop = threading.Event()
            self.capture_control = types.SimpleNamespace(stop=stop.set)
            self._aspect_reported = False
            threading.Thread(target=self._capture_loop, args=(stop,),
                             name="lumine2-capture", daemon=True).start()

        def _capture_loop(self, stop):
            try:
                while not stop.is_set():
                    started = time.monotonic()
                    window = hyprland.window(self.game_hwnd or hyprland.active())
                    if window:
                        (x, y), (width, height) = window["at"], window["size"]
                        image = subprocess.run(
                            ["grim", "-c", "-t", "ppm", "-g", f"{x},{y} {width}x{height}", "-"],
                            check=True, capture_output=True).stdout
                        frame = cv2.imdecode(np.frombuffer(image, np.uint8), cv2.IMREAD_COLOR)
                        if frame is None:
                            raise RuntimeError("grim returned an unreadable frame")
                        if self.game_hwnd and not self._aspect_reported and abs(width / height - ASPECT) > 0.01:
                            self._aspect_reported = True
                            print(f"Game window is {width}x{height}; cropping the centre to 16:9. "
                                  "Set the game to 1920x1080 so the HUD stays in view.", flush=True)
                        self._store_frame(_crop(frame))
                    stop.wait(max(0, CAPTURE_INTERVAL - (time.monotonic() - started)))
            except Exception as exc:
                self._capture_failed(exc)
            finally:
                self.capture_closed.set()

        def _attach_game(self):
            name = self.process_name.casefold()
            windows = [client for client in hyprland.clients()
                       if client["mapped"] and name in {client["class"].casefold(),
                                                        _executable(client["pid"]).casefold()}]
            if not windows:
                raise RuntimeError(f"No visible window for running game process {self.process_name!r}")
            if len({client["pid"] for client in windows}) > 1:
                raise RuntimeError(f"Multiple games match {self.process_name!r}; keep only one instance open")
            window = max(windows, key=lambda client: client["size"][0] * client["size"][1])
            self.game_hwnd, self.game_pid = int(window["address"], 16), window["pid"]
            print(f"Attached to {self.process_name} (PID {self.game_pid})", flush=True)

        def _assert_game_focus(self):
            import win32gui

            self._check_stop()
            if not self.game_hwnd:
                return False
            if not win32gui.IsWindow(self.game_hwnd):
                raise RuntimeError("The selected game window has closed")
            if win32gui.GetForegroundWindow() == self.game_hwnd:
                return False
            held_keys = self.active_keys.copy()
            started = time.monotonic()
            while True:
                self._execute_no_op_action()
                print("Game lost focus; input paused until the game is focused again. "
                      "(Ctrl+F12 stops)", flush=True)
                if not self._wait_for_game_focus(FOCUS_PAUSE_SECONDS):
                    raise RuntimeError(
                        f"Game focus was lost for {FOCUS_PAUSE_SECONDS} seconds; aborting input")
                for key in held_keys:
                    self._check_stop()
                    if (not win32gui.IsWindow(self.game_hwnd) or
                            win32gui.GetForegroundWindow() != self.game_hwnd):
                        break
                    self.active_keys.add(key)
                    self._set_key(key, True)
                else:
                    break
            self._focus_wait_seconds += time.monotonic() - started
            print("Game focus restored; resuming.", flush=True)
            return True

        def reset(self, seed=None, options=None):
            gym.Env.reset(self, seed=seed)
            self._check_stop()
            self._execute_no_op_action()
            if self.process_name:
                self._attach_game()
                self.refocus_game_window()
            else:
                self.game_hwnd = hyprland.active()
                self.game_pid = (hyprland.window(self.game_hwnd) or {}).get("pid")
            if hyprland.caps_lock():
                self.active_keys.add("capslock")
                try:
                    self._set_key("capslock", True)
                finally:
                    self._release_keys({"capslock"})
            self._set_key("shift", False)
            self._set_key("alt", False)
            if self.process_name:
                with self.frame_lock:
                    self.frame_buffer = None
            return self._get_obs()

    return LinuxGameEnv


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
    global hyprland
    hyprland = Hyprland()
    _install_shims()
    home = Path(os.environ.get("LUMINE2_HOME", Path.home() / ".local/share/lumine2")) / "client"
    home.mkdir(parents=True, exist_ok=True)
    config = home / "config.json"
    if not config.exists():
        shutil.copyfile(Path(os.environ["LUMINE2_DEFAULT_CONFIG"]), config)
        config.chmod(0o644)
    os.chdir(home)
    open_devices()

    from lumine2_client import cli, textlog
    from lumine2_client.env import game_env
    from lumine2_client.run import run_loop

    game_env.GeneralGameEnv = _environment()
    cli.StopController = _stop_controller()
    textlog.install()
    try:
        cli.run_evaluation(run_loop, argv)
    finally:
        _keyboard.close()
        _mouse.close()


if __name__ == "__main__":
    main()
