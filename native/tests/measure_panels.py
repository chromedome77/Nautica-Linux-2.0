"""Read original grim captures, without scaling or replacing any pixels.

Run with the parity directory as the argument. Use the light Finder and dark
gallery at 1280 x 720 with a 44 point Dock. The extra 2x captures are at
2048 x 1200 with a 2x output scale and Fit selected. The visible shadows
and separate battery indicator are outside the measured panel frames.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image


def read(folder, name):
    with Image.open(folder / f"V031-{name}.png") as image:
        return np.asarray(image.convert("RGB"), dtype=np.int16)


def extent(mask, border, minimum=50):
    # Long runs of background exclude antialiasing, icons and labels.
    x = np.flatnonzero(mask.sum(axis=0) >= 40)
    y = np.flatnonzero(mask.sum(axis=1) >= minimum)
    return tuple(map(int, (x[0]-border, y[0]-border,
                           x[-1]-x[0]+1+2*border, y[-1]-y[0]+1+2*border)))


def check(label, actual, expected):
    if actual != expected:
        raise ValueError(f"{label} was {actual}, expected {expected}")
    x, y, w, h = actual
    print(f"{label:16} {w:3} × {h:3} at ({x}, {y})")


def main(folder):
    # The solid interior ends one pixel before the edge at 1x. At 2x the
    # outline is two pixels wide with one antialiased transition pixel.
    for name, rgb, expected in [
        ("Display", (214,215,218), (450,142,598,428)),
        ("Battery", (185,185,239), (439,198,620,382)),
        ("Weather", (26,52,87), (439,67,620,578)),
        ("Toolbar", (244,244,246), (265,101,750,542)),
        ("Options", (244,244,246), (451,117,378,486)),
        ("Server", (244,244,246), (410,250,460,219)),
        ("Info", (255,255,255), (488,122,304,475)),
        ("Server2x", (244,244,246), (20,27,920,438)),
        ("Display2x", (214,215,218), (21,20,598,428)),
        ("Battery2x", (185,185,239), (40,88,620,382)),
        ("Weather2x", (26,52,87), (1,6,620,578)),
    ]:
        pixels = read(folder, name)
        mask = np.max(abs(pixels-rgb), axis=2) <= (8 if name == "Weather" else 0)
        if name in {"Display","Battery","Weather"}:
            # Ignore the desktop, Dock and menu outside the gallery pane.
            mask[:, :390] = mask[:, 1090:] = False
            mask[:67] = mask[645:] = False
        if name == "Info":
            # Finder also has a white background beyond the inspector shadow.
            mask[:, :472] = mask[:, 808:] = False
            mask[:104] = mask[614:] = False
        check(name, extent(mask, 3 if name.endswith("2x") else 1), expected)

    # The translucent Downloads panel has a brighter perimeter in dark mode.
    pixels = read(folder, "Grid")
    rim = (pixels[:,:,1] >= 94) & (pixels[:,:,1] < 125)
    rim[:, :495] = rim[:, 844:] = False
    rim[:387] = rim[638:] = False
    check("Downloads", extent(rim, 0, minimum=240), (502,393,334,237))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
