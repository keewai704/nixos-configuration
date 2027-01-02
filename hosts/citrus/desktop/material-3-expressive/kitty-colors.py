import json
import os
import subprocess
import sys
from pathlib import Path

c = json.load(sys.stdin)
ansi = ["background", "red", "green", "yellow", "blue", "accent", "accentHover", "text"]
bright = ["border", *ansi[1:]]
colors = {
    "background": c["background"],
    "foreground": c["text"],
    "cursor": c["accent"],
    "cursor_text_color": c["accentText"],
    "selection_background": c["accent"],
    "selection_foreground": c["accentText"],
    "url_color": c["blue"],
    "active_border_color": c["accent"],
    "inactive_border_color": c["border"],
    "active_tab_background": c["accent"],
    "active_tab_foreground": c["accentText"],
    "inactive_tab_background": c["surface"],
    "inactive_tab_foreground": c["textMuted"],
    **{f"color{index}": c[name] for index, name in enumerate(ansi + bright)},
}

state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
path = state / "desktop-palette/kitty.conf"
path.parent.mkdir(parents=True, exist_ok=True)
temporary = path.with_suffix(".tmp")
temporary.write_text("".join(f"{key} {value}\n" for key, value in colors.items()))
temporary.replace(path)
subprocess.run(["@pkill@", "-USR1", "-u", str(os.getuid()), "-x", r"\.?kitty(-wrapped)?"], check=False)
