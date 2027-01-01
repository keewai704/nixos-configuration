import getpass
import json
import os
import subprocess
import sys
from pathlib import Path

from palette import from_schemes

schemes = json.loads(
    Path(f"/tmp/kde-material-you-colors-{getpass.getuser()}.json").read_text()
)
dark = not schemes["light"]
palette = json.dumps(from_schemes(schemes, dark))

failed = subprocess.run([sys.argv[1]], check=False).returncode != 0
scheme = "prefer-dark" if dark else "prefer-light"
subprocess.run(
    ["dconf", "write", "/org/gnome/desktop/interface/color-scheme", f"'{scheme}'"],
    check=False,
)

config = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
for hook in sorted((config / "desktop-palette/hooks").iterdir()):
    result = subprocess.run([hook], input=palette, text=True, check=False)
    if result.returncode != 0:
        print(f"{hook.name} exited with {result.returncode}", file=sys.stderr)
        failed = True
sys.exit(failed)
