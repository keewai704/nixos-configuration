import json
import os
import re
import sys
from pathlib import Path

NAMES = sys.argv[1]
c = json.load(sys.stdin)


def color(name):
    if "error" in name:
        return c["red"]
    if "success" in name:
        return c["green"]
    if "warning" in name:
        return c["yellow"]
    if "link" in name:
        return c["blue"]
    if "decoration" in name or "selected_bg" in name:
        return c["accent"]
    if "selected_fg" in name:
        return c["accentText"]
    if "borders" in name or "border" in name:
        return c["border"]
    if "insensitive" in name and ("fg" in name or "foreground" in name):
        return c["textMuted"]
    if re.search("fg|text|foreground", name):
        return c["text"]
    if name == "insensitive_unfocused_color" or name == "unfocused_insensitive_color":
        return c["textMuted"]
    if re.search("button|tooltip_background", name):
        return c["surfaceHover"]
    if re.search("base|view|paper", name):
        return c["background"]
    return c["surface"]


lines = "".join(
    f"@define-color {name}_breeze {color(name)};\n"
    for name in Path(NAMES).read_text().split()
)
config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
for version in ("3.0", "4.0"):
    path = config / f"gtk-{version}/colors.css"
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text(lines)
    temporary.replace(path)
