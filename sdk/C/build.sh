#!/bin/sh
# Build libpacific.so and, next to it, style/ with PacificKit's own colours, style sheet and symbols.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; project="${PACIFIC_KIT:-/usr/lib/pacific-shell}"; out="$(realpath -m "${1:-$here/../build/lib}")"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir -p "$out/style/symbols"
xml="$(pkg-config --variable=pkgdatadir wayland-protocols)/staging/ext-background-effect/ext-background-effect-v1.xml"
wayland-scanner client-header "$xml" "$work/effect-client.h"
wayland-scanner private-code "$xml" "$work/effect.c"
time="$(pkg-config --variable=pkgdatadir wayland-protocols)/stable/presentation-time/presentation-time.xml"
wayland-scanner client-header "$time" "$work/presentation-time-client.h"
wayland-scanner private-code "$time" "$work/presentation-time.c"
# PACIFIC_PARTS names the files for an app that brings a library of its own and needs only some of them.
set -- "$here"/*.c
if [ -n "${PACIFIC_PARTS:-}" ]; then set --; for part in $PACIFIC_PARTS; do set -- "$@" "$here/$part.c"; done; fi
cc -std=gnu17 -O2 -g -Wall -Wno-deprecated-declarations -shared -fPIC -fvisibility=hidden -fstack-protector-strong -Wl,-z,relro,-z,now,-soname,libpacific.so \
  -I"$work" -I"$here" "$@" "$here/../../glass/client.c" "$work"/*.c -o "$out/libpacific.so" \
  $(pkg-config --cflags --libs gtk+-3.0 gdk-wayland-3.0 wayland-client gtk-layer-shell-0) -lm -ldl
cp "$project"/pacifickit/symbols.d/*.svg "$out/style/symbols/"
cp "$here/../symbols/symbols.txt" "$here/../symbols/LICENSE.framework7-icons" "$out/style/"
python3 -I - "$project" "$out/style" <<'P'
import sys
project, out = sys.argv[1:]
sys.path.insert(0,project)
import os
os.environ["PACIFIC_GLASS"] = "0"
import pacifickit as pk
from pathlib import Path

sheet = (Path(project)/"pacifickit/style.css").read_text()+"""
.pk-canvas { background: transparent; }
.pk-hit, .pk-hit:hover, .pk-hit:active, .pk-hit:backdrop, .pk-hit:disabled { background: none; border: 0; box-shadow: none; padding: 0; min-height: 0; min-width: 0; outline: none; }
/* The content clips itself to the window's corners, the bar can't */
.pk-window .pk-title, .pk-window .pk-title:backdrop { border-radius: 16px 16px 0 0; }
.pk-window.maximized .pk-title, .pk-window.fullscreen .pk-title, .pk-window.tiled .pk-title { border-radius: 0; }
.pk-button.pk-small, .pk-popup.pk-small button { font-size: 11px; min-height: 18px; padding: 0 9px; border-radius: 6px; }
.pk-button.pk-mini, .pk-popup.pk-mini button { font-size: 10px; min-height: 14px; padding: 0 7px; border-radius: 5px; }
.pk-button.pk-large, .pk-popup.pk-large button { min-height: 30px; padding: 0 16px; border-radius: 9px; }
.pk-field.pk-small, .pk-filter.pk-small { font-size: 11px; min-height: 20px; padding: 0 6px; border-radius: 6px; }
.pk-field.pk-mini, .pk-filter.pk-mini { font-size: 10px; min-height: 16px; padding: 0 5px; border-radius: 5px; }
.pk-field.pk-large, .pk-filter.pk-large { min-height: 30px; }
.pk-field.pk-bare, .pk-field.pk-bare:focus { background: none; border: 0; box-shadow: none; padding: 0; min-height: 18px; border-radius: 0; }
.pk-switch.pk-small { min-height: 18px; min-width: 32px; } .pk-switch.pk-small slider { min-width: 14px; min-height: 14px; }
.pk-switch.pk-mini { min-height: 14px; min-width: 25px; } .pk-switch.pk-mini slider { min-width: 10px; min-height: 10px; }
.pk-arrow { color: @pk_dim; margin-right: -4px; }
.pk-button.pk-primary .pk-arrow { color: white; }
.pk-boxed { background: @pk_field; border: 1px solid @pk_line; border-radius: 8px; padding: 4px 3px; }
.pk-boxed .pk-editor, .pk-boxed .pk-editor text { background: none; }
.pk-shortcut { color: alpha(@pk_text,.5); margin-left: 26px; }
.pk-dropdown menuitem:hover .pk-shortcut { color: white; }
.pk-dropdown .pk-destructive { color: #ff453a; }
.pk-dropdown .pk-destructive:hover { color: white; background: #ff453a; }
.pk-editor, .pk-editor text { background: @pk_field; color: @pk_text; font-size: 13px; caret-color: @pk_accent; }
"""
for dark in (False,True):
    for glass in (False,True):
        colors = {**pk.PALETTE[dark],**(pk.LIVE[dark] if glass else {}),"accent":pk.ACCENT}
        (Path(out)/f"{'dark' if dark else 'light'}{'-glass' if glass else ''}.css").write_text("".join(f"@define-color pk_{k} {v};\n" for k, v in colors.items())+sheet)
from pacifickit import symbols
names = next(v for v in vars(symbols).values() if isinstance(v,dict) and "trash" in v)
(Path(out)/"symbols.tsv").write_text("".join(f"{k}\t{v}\n" for k, v in sorted(names.items())))
P
