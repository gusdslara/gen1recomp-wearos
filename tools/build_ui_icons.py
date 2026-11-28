"""Rasterize the UI icon atlases from pinned upstream Lucide SVGs.

Lucide (https://lucide.dev) is ISC licensed; see assets/ui/lucide/LICENSE.
Every atlas is a horizontal strip of white 96 px cells (tinted at draw time),
in the cell order listed here, which src/ui/kit/Icons.lua mirrors.

Requires rsvg-convert and ImageMagick.  Run from anywhere:
    python3 tools/build_ui_icons.py
"""
from pathlib import Path
import subprocess
import tempfile
import urllib.request

COMMIT = "f06ac67e33d645c40b8ce19a0419c85c5d7dd751"
BASE = f"https://raw.githubusercontent.com/lucide-icons/lucide/{COMMIT}"

ATLASES = {
    "icons.png": [
        "settings", "x", "arrow-left-right", "puzzle", "search", "globe",
        "paintbrush", "download", "pencil", "folder", "upload", "file-pen-line",
        "trash", "check", "chevron-right", "lock", "lock-open", "mail",
    ],
    "editor.png": [
        "chevron-left", "chevron-up", "chevron-down", "plus", "minus", "undo-2",
        "redo-2", "save", "rotate-ccw", "ellipsis", "copy", "heart", "package",
        "backpack", "list-filter", "arrow-up", "arrow-down", "arrow-left",
        "arrow-right", "arrow-up-down", "eye", "award", "book-open",
        "shield-check", "map-pin", "grid-2x2", "sliders-horizontal", "expand",
        "chevrons-up", "users", "user-round", "wallet", "flag", "sparkles",
        "shuffle", "folder-open",
    ],
    # the launcher shell (src/shell/)
    "shell.png": [
        "qr-code", "info", "layout-grid", "send", "calendar-clock", "smartphone",
        "wifi", "log-out", "power", "clock", "file-plus", "menu", "circle-play",
        "gamepad-2", "medal", "book-open-text", "square-plus", "watch",
    ],
}


def fetch(url):
    with urllib.request.urlopen(url, timeout=30) as response:
        return response.read().decode("utf-8")


def main():
    root = Path(__file__).resolve().parent.parent
    out_dir = root / "assets/ui/lucide"
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "LICENSE").write_text(fetch(f"{BASE}/LICENSE"))
    with tempfile.TemporaryDirectory(prefix="ui-icons-") as directory:
        for atlas, names in ATLASES.items():
            images = []
            for name in names:
                svg = Path(directory) / (name + ".svg")
                png = svg.with_suffix(".png")
                source = fetch(f"{BASE}/icons/{name}.svg")
                svg.write_text(source.replace('stroke="currentColor"', 'stroke="#ffffff"'))
                subprocess.run(["rsvg-convert", "-w", "96", "-h", "96", "-o", str(png), str(svg)],
                               check=True)
                images.append(str(png))
            subprocess.run(["magick", *images, "+append", str(out_dir / atlas)], check=True)
            print(f"{atlas}: {len(names)} icons")


if __name__ == "__main__":
    main()
