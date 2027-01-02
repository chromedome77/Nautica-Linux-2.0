#!/bin/bash
# In a disposable Wayland session: tests/antialias.sh 8, or LIBGL_ALWAYS_SOFTWARE=1 tests/antialias.sh 0.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xml=$(pkg-config --variable=pkgdatadir wayland-protocols)/stable/xdg-shell/xdg-shell.xml
wayland-scanner client-header "$xml" "$work/xdg-shell.h"
wayland-scanner private-code "$xml" "$work/xdg-shell.c"
python3 -I - > "$work/shaders.h" <<'PY'
import json
from pathlib import Path
code=Path("Swift/Drawing/Renderer.swift").read_text()
for stage in ("vertex","fragment"):
    source=code.split('private let '+stage+' = """')[1].split('"""')[0]
    print(f"static const char *{stage}={json.dumps(source)};")
PY
cc -O2 -I"$work" tests/Antialias.c Swift/Bridge/Terminal.c "$work/xdg-shell.c" -o "$work/check" \
    $(pkg-config --cflags --libs wayland-client wayland-cursor wayland-egl egl glesv2 freetype2 libpng libturbojpeg xkbcommon libseccomp vterm harfbuzz glib-2.0) -lm
"$work/check" "$@"
