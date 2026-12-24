#!/bin/bash
set -eo pipefail
ulimit -c 0
cd "$(dirname "$0")"
out=$(realpath -m "$1")
mkdir -p "$out/icons"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
xml=$(pkg-config --variable=pkgdatadir wayland-protocols)/stable/xdg-shell/xdg-shell.xml
wayland-scanner client-header "$xml" "$work/xdg-shell.h"
wayland-scanner private-code "$xml" "$work/xdg-shell.c"
deps="wayland-client wayland-cursor wayland-egl egl glesv2 freetype2 libpng libturbojpeg xkbcommon libseccomp vterm harfbuzz"
cc -Wall -Wextra -Wno-unused-parameter -fstack-protector-strong -fPIC -O3 -I"$work" $(pkg-config --cflags $deps) -c Swift/Bridge.c -o "$work/bridge.o"
cc -Wall -Wextra -Wno-unused-parameter -fPIC -O2 $(pkg-config --cflags vterm) -c Swift/Terminal.c -o "$work/terminal.o"
cc -Wall -Wextra -Wno-unused-parameter -O2 tests/Terminal.c $(pkg-config --cflags --libs vterm) -o "$work/terminal-test"
"$work/terminal-test"
cc -Wall -fPIC -O2 -shared GnomeDisplay.c $(pkg-config --cflags --libs libpipewire-0.3) -o "$out/GnomeDisplay.so"
cc -fPIC -O2 -c "$work/xdg-shell.c" -o "$work/xdg.o"
compiler=swiftc
if [[ -n $SWIFTC ]]; then
    compiler=$SWIFTC
elif [[ -x $HOME/.local/share/pacific-swift/toolchain/usr/bin/swiftc ]]; then
    compiler=$HOME/.local/share/pacific-swift/toolchain/usr/bin/swiftc
    export LD_LIBRARY_PATH="$HOME/.local/share/pacific-swift/compat"
fi
mkdir -p "$out/Kit"
"$compiler" -O -whole-module-optimization -parse-as-library -static-stdlib \
    -emit-module -module-name PacificNativeKit -emit-module-path "$out/Kit/PacificNativeKit.swiftmodule" \
    -emit-object Kit/*.swift -o "$work/Kit.o"
ar rcs "$out/Kit/libPacificNativeKit.a" "$work/Kit.o"
"$compiler" -O -static-stdlib -I "$out/Kit" tests/Geometry.swift "$out/Kit/libPacificNativeKit.a" -o "$work/geometry"
"$work/geometry" tests/hybrid.tsv
"$compiler" -O -static-stdlib -I "$out/Kit" tests/Behavior.swift "$out/Kit/libPacificNativeKit.a" -o "$work/behavior"
mkdir "$work/storage"
"$work/behavior" "$work/storage"
"$compiler" -O -whole-module-optimization -static-stdlib -I "$out/Kit" "$work/Kit.o" -import-objc-header Swift/Bridge.h \
    Swift/*.swift "$work/terminal.o" "$work/bridge.o" "$work/xdg.o" $(pkg-config --libs $deps) \
    -Xlinker -z -Xlinker relro -Xlinker -z -Xlinker now -o "$out/PacificNative"
"$compiler" -O -static-stdlib -I "$out/Kit" Verify.swift "$out/Kit/libPacificNativeKit.a" -o "$out/pacific-native-check"
"$compiler" -O -static-stdlib Pilot.swift -o "$out/pacific-native-pilot"
for icon in icons/*.svg; do
    rsvg-convert -w 96 -h 96 "$icon" > "$out/icons/$(basename "$icon" .svg).png"
done
python3 -I art.py "$out/icons"
# Optional: Preview's colours on an NVIDIA card. Without it they are calculated on the processor.
rm -f "$out/libpacific-photo.so"
nvcc=${NVCC:-/opt/cuda/bin/nvcc}
if [[ -x $nvcc ]]; then
    "$nvcc" -std=c++17 -O3 --fmad=false --shared --cudart=static -Xcompiler=-fPIC,-fvisibility=hidden,-fstack-protector-strong \
        -Xlinker=-z,relro,-z,now,-z,noexecstack --generate-code=arch=compute_120,code=sm_120 --generate-code=arch=compute_75,code=compute_75 \
        photo_gpu.cu -o "$out/libpacific-photo.so"
fi
cp characters.tsv "$out/icons/characters.tsv"
python3 -I sounds.py "$out/sounds"
