#!/bin/sh
# Builds the patched window server: build.sh [labwc-0.20.3.tar.gz]
set -eu
here=$(cd "$(dirname "$0")" && pwd)
source=${1:-$HOME/Desktop/PacificKit/compositor/labwc-0.20.3.tar.gz}
sum=1e70a5b74f149c5b47da76063dbdf967c44b2d7b6e94d3fdf65f70fc252f65c9
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cp "$source" "$work/source.tar.gz"
echo "$sum  $work/source.tar.gz" | sha256sum -c --quiet
mkdir "$work/labwc"; tar xf "$work/source.tar.gz" -C "$work/labwc" --strip-components=1
cd "$work/labwc"
patch -p1 --quiet < "$here/panes.patch"
patch -p1 --quiet < "$here/frames.patch"
patch -p1 --quiet < "$here/file-drag.patch"
patch -p1 --quiet < "$here/app-clipboard.patch"
patch -p1 --quiet < "$here/sealed.patch"
cp "$here/app-clipboard.c" src/
cp "$here/sealed.c" src/
cp "$here/file-drag.c" src/
export PATH=/usr/bin; unset LD_LIBRARY_PATH
arch-meson . build -Dxwayland=enabled -Dman-pages=disabled -Dwerror=false >/dev/null
ninja -C build labwc
strip build/labwc
install -m755 build/labwc "$here/labwc"
