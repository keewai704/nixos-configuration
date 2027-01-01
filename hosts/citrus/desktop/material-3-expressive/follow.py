import configparser
import json
import os
import sys
import time
from pathlib import Path

HOOK = sys.argv[1]
VARIANTS = {
    "monochrome": 3,
    "neutral": 4,
    "tonal-spot": 5,
    "vibrant": 6,
    "expressive": 1,
    "fidelity": 2,
}


def directory(variable, default):
    return Path(os.environ.get(variable) or Path.home() / default)


state = directory("XDG_STATE_HOME", ".local/state")
try:
    settings = json.loads((state / "shoji-bar-4/settings.json").read_text())
except FileNotFoundError:
    settings = {}

mode = settings.get("mode", "dark")
light = mode == "light" or mode == "auto" and 7 <= time.localtime().tm_hour < 19
custom = {
    "light": str(light),
    "scheme_variant": str(VARIANTS.get(settings.get("palette"), 5)),
    "spec_version": "2025",
    "disable_konsole": "True",
    "on_change_hook": HOOK,
}
wallpaper = settings.get("wallpaper")
if settings.get("seed_from_wallpaper") and wallpaper and os.path.exists(wallpaper):
    custom["file"] = wallpaper
else:
    custom["color"] = settings.get("seed") or "#6750a4"

config = configparser.ConfigParser(interpolation=None)
config["CUSTOM"] = custom
path = directory("XDG_CONFIG_HOME", ".config") / "kde-material-you-colors/config.conf"
path.parent.mkdir(parents=True, exist_ok=True)
temporary = path.with_suffix(".tmp")
with temporary.open("w", encoding="utf-8") as handle:
    config.write(handle)
temporary.replace(path)
