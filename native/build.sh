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
deps="wayland-client wayland-cursor wayland-egl egl glesv2 freetype2 libpng libturbojpeg xkbcommon libseccomp"
cc -Wall -Wextra -Wno-unused-parameter -fstack-protector-strong -fPIC -O3 -I"$work" $(pkg-config --cflags $deps) -c Swift/Bridge.c -o "$work/bridge.o"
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
    Swift/*.swift "$work/bridge.o" "$work/xdg.o" $(pkg-config --libs $deps) \
    -Xlinker -z -Xlinker relro -Xlinker -z -Xlinker now -o "$out/PacificNative"
"$compiler" -O -static-stdlib -I "$out/Kit" Verify.swift "$out/Kit/libPacificNativeKit.a" -o "$out/pacific-native-check"
"$compiler" -O -static-stdlib Pilot.swift -o "$out/pacific-native-pilot"
for icon in icons/*.svg; do
    rsvg-convert -w 96 -h 96 "$icon" > "$out/icons/$(basename "$icon" .svg).png"
done
python3 -I art.py "$out/icons"
# Render the optional installed guest icons once, without a runtime SVG toolkit.
for name in org.gnome.Calculator org.gnome.TextEditor org.gnome.FileRoller org.gnome.Evince org.xfce.mousepad org.xfce.thunar org.gnome.Loupe org.gnome.baobab; do
    icon=/usr/share/icons/hicolor/scalable/apps/$name.svg
    if [ -r "$icon" ]; then rsvg-convert -w 96 -h 96 "$icon" > "$out/icons/$name.png"; fi
done
