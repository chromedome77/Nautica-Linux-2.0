#!/bin/bash
set -eu
tool="$1/Contents/MacOS/Tidepool"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp"
for scene in "land 12 m away at sunset" "astronomy" "nautical and rain" "aerospace" "particles and 100000 particles" "2d"; do
    image="$tmp/$scene.png"
    "$tool" --render "$scene" 1 "$image"
    test "$(stat --format=%s "$image")" -gt 8000
done
# Ramps finishes before 6 s. Hold water and physics at that final frame while
# the independent weather clocks can still advance between samples.
for scene in "sunset bay and still trees" "sunset bay and still trees and moving clouds" "forest trail" "sunset bay and still trees and day cycle"; do
    "$tool" --render "$scene" 6 "$tmp/zero.png"
    "$tool" --render "$scene" 7 "$tmp/one.png"
    if [[ "$scene" == "sunset bay and still trees" ]]; then
        cmp "$tmp/zero.png" "$tmp/one.png"
    else
        if cmp -s "$tmp/zero.png" "$tmp/one.png"; then echo "Frozen motion in $scene";exit 1;fi
    fi
    mv "$tmp/zero.png" "$tmp/$scene-0.png";mv "$tmp/one.png" "$tmp/$scene-1.png"
done
before=$(sha256sum "$image")
if "$tool" --render 'solar flare' 1 "$tmp/unknown.png" 2>/dev/null; then exit 1; fi
if "$tool" --render 'orbit' 0 "$image" 2>/dev/null; then exit 1; fi
test "$before" = "$(sha256sum "$image")"
test ! -e "$tmp/unknown.png"
echo "Passed independent sky, time and tree motion, frozen scene, five play boxes, 2D, invalid command and protection of existing images."
