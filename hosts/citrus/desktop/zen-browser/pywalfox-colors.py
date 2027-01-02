import json
import os
import subprocess
import sys

c = json.load(sys.stdin)
order = (
    "background", "red", "green", "accent",
    "blue", "accentHover", "textMuted", "surface",
    "border", "red", "accent", "yellow",
    "blue", "accentHover", "textMuted", "text",
)
home = os.path.expanduser("~")
config = os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config")
state = os.environ.get("XDG_STATE_HOME") or os.path.join(home, ".local", "state")
try:
    with open(os.path.join(state, "shoji-bar-4", "settings.json"), encoding="utf-8") as handle:
        wallpaper = json.load(handle).get("wallpaper")
except FileNotFoundError:
    wallpaper = None
data = {
    "wallpaper": wallpaper or "@wallpaper@",
    "alpha": "100",
    "colors": {f"color{index}": c[key] for index, key in enumerate(order)},
}

path = os.path.join(config, "@cache@", "wal", "colors.json")
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path + ".tmp", "w", encoding="utf-8") as handle:
    json.dump(data, handle, indent=2)
os.replace(path + ".tmp", path)

subprocess.run(["@pywalfox@", "update"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
