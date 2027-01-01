#!/bin/bash
# Quick check from source. With an evidence directory, also run the headless compositor.
set -euo pipefail
evidence=""
if (( $# )); then evidence=$(realpath -m "$1"); fi
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
./build.sh "$work/usr/lib/pacific-native/share" --frames
export PACIFIC_FRAME_THEMES="$work/usr/lib/pacific-native/share/themes"
python3 -IB -m unittest discover -s tests -p test_frames.py
if [[ -n $evidence ]]; then
    dest="$work/usr/lib/pacific-native"
    mkdir -p "$dest/windowserver"
    cp -r *.py Info.plist labwc host "$dest"
    cp windowserver/{build.sh,*.patch,file-drag.c,app-clipboard.c,sealed.c} "$dest/windowserver/"
    "$dest/windowserver/build.sh" "${LABWC_SOURCE:-}" > "$work/build.log" || { cat "$work/build.log"; exit 1; }
    python3 -IB tests/frames.py "$work" "$evidence"
fi
