#!/bin/bash
# Build libpacificweb.so and pacificweb-helper. CEF is the folder of the package cef: /usr, or where it was unpacked.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; out="$(realpath -m "${1:-$here/../build/lib}")"; cef="$(realpath "${CEF:-/usr}")"
work="${PACIFICWEB_BUILD:-$here/../build/engine}"; mkdir -p "$out" "$work/wrapper"
include="$cef/include/cef"; [ -d "$include" ] || { echo "The package cef is missing" >&2; exit 1; }
flags="-std=c++20 -O2 -g -fPIC -fvisibility=hidden -fvisibility-inlines-hidden -fno-rtti -fstack-protector-strong -DUSING_CEF_SHARED -DNDEBUG -DCEF_API_VERSION=15800 -I$include -I$here"
# The C++ side of CEF comes as source and fits every later libcef through its stable interface.
wrapper="$(find "$cef" -type d -name libcef_dll -not -path "*/include/*" | head -1)"
[ -f "$work/wrapper/$(basename "$cef").done" ] || {
	find "$wrapper" -name '*.cc' | xargs -P "$(nproc)" -I{} sh -c 'g++ '"$flags"' -w -DWRAPPING_CEF_SHARED -I"$2" -c "$1" -o "$3/$(echo "$1" | md5sum | cut -c1-16).o"' _ {} "$(dirname "$wrapper")" "$work/wrapper"
	ar rcs "$work/wrapper.a" "$work"/wrapper/*.o; touch "$work/wrapper/$(basename "$cef").done"; }
gtk="$(pkg-config --cflags gtk+-3.0 gdk-wayland-3.0)"
pids=""
for part in draw view page engine helper; do g++ $flags -Wall -Wno-deprecated-declarations $gtk -c "$here/$part.cc" -o "$work/$part.o" & pids="$pids $!"; done
for p in $pids; do wait "$p"; done
run="${CEF_RUN:-/usr/lib/cef}"
g++ -shared -Wl,-z,relro,-z,now,-soname,libpacificweb.so "$work"/{draw,view,page,engine}.o "$work/wrapper.a" -L"$cef/lib/cef" -lcef -Wl,-rpath,"$run" \
  $(pkg-config --libs gtk+-3.0 gdk-wayland-3.0 wayland-client wayland-egl egl glesv2) -o "$out/libpacificweb.so" &
g++ "$work/helper.o" "$work/wrapper.a" -L"$cef/lib/cef" -lcef -Wl,-z,relro,-z,now,-rpath,"$run" -o "$out/pacificweb-helper" & wait
