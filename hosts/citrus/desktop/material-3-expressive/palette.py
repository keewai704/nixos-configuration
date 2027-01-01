import json
import sys


def from_schemes(schemes, dark):
    mode = "dark" if dark else "light"
    roles = schemes["schemes"][mode]
    custom = {
        name: color[mode]["color"] for name, color in schemes["custom"].items()
    }
    return {
        "background": roles["surface"],
        "surface": roles["surfaceContainer"],
        "surfaceHover": roles["surfaceContainerHighest"],
        "border": roles["outlineVariant"],
        "text": roles["onSurface"],
        "textMuted": roles["onSurfaceVariant"],
        "accent": roles["primary"],
        "accentHover": roles["secondary"],
        "accentText": roles["onPrimary"],
        "red": roles["error"],
        "green": custom["positive"],
        "yellow": custom["neutral"],
        "blue": custom["link"],
    }


if __name__ == "__main__":
    from kde_material_you_colors.utils.m3_scheme_utils import (
        get_material_you_colors,
    )

    schemes = get_material_you_colors(sys.argv[1], 0, "image", 5, 1, 1, 0, "2025")
    json.dump(from_schemes(schemes, True), sys.stdout)
