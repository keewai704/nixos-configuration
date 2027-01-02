import json
import os
import sys

colors = json.load(sys.stdin)


def channels(value):
    value = value.lstrip("#")
    return [int(value[index:index + 2], 16) for index in (0, 2, 4)]


def mix(start, end, percent):
    return [(a * (100 - percent) + b * percent) // 100 for a, b in zip(channels(start), channels(end))]


c = colors
variables = {
    "accent-1": channels(c["accent"]),
    "accent-2": channels(c["accentHover"]),
    "background": channels(c["background"]),
    "color-1": mix(c["background"], c["surface"], 33),
    "color-3": mix(c["background"], c["surface"], 66),
    "color-4": channels(c["surface"]),
    "color-2": mix(c["surface"], c["surfaceHover"], 50),
    "color-6": channels(c["surfaceHover"]),
    "color-5": mix(c["surfaceHover"], c["border"], 50),
}
for hue in ("red", "green", "blue", "yellow"):
    variables[hue] = channels(c[hue])
    variables[f"{hue}-hover"] = mix(c[hue], c["text"], 20)

lines = "".join(f"  --st-{name}: {', '.join(map(str, rgb))};\n" for name, rgb in variables.items())
css = (
    ":root * {\n"
    "  font-family: @fonts@, sans-serif !important;\n"
    "}\n"
    f":root:root {{\n{lines}}}\n"
)

path = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "millennium", "quick.css")
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w", encoding="utf-8") as handle:
    handle.write(css)
