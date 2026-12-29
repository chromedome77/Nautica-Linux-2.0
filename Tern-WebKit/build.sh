#!/bin/bash
# WebKit as libpacificweb.so. Arch's signed webkit2gtk-4.1 lies unpacked in .engine/root until it is installed.
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p .build
root=$PWD/.engine/root/usr; [ -e /usr/include/webkitgtk-4.1 ] && root=/usr
g++ -std=c++20 -O2 -fPIC -shared -fvisibility=hidden -fvisibility-inlines-hidden -fstack-protector-strong -Wall -Wno-deprecated-declarations ${STRICT--DSTRICT} webkit.cc \
  -I. -I$root/include/webkitgtk-4.1 $(pkg-config --cflags gtk+-3.0 libsoup-3.0) -L$root/lib -lwebkit2gtk-4.1 -ljavascriptcoregtk-4.1 $(pkg-config --libs gtk+-3.0) \
  -Wl,-z,relro,-z,now,-z,defs,-soname,libpacificweb.so -o .build/libpacificweb.so
