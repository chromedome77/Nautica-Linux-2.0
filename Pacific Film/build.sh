#!/bin/sh
set -eu
cd "$(dirname "$0")"; mkdir -p build
P=$(pkg-config --variable=pkgdatadir wayland-protocols)
gen() { wayland-scanner client-header "$P/$1" "build/$2.h"; wayland-scanner private-code "$P/$1" "build/$2.c"; }
gen staging/ext-image-copy-capture/ext-image-copy-capture-v1.xml capture
gen staging/ext-image-capture-source/ext-image-capture-source-v1.xml source
gen staging/ext-foreign-toplevel-list/ext-foreign-toplevel-list-v1.xml toplevel
gen stable/linux-dmabuf/linux-dmabuf-v1.xml dmabuf
L="wayland-client gbm libdrm libavcodec libavutil libavfilter libavformat"
cc -std=gnu17 -O2 -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations -Ibuild $(pkg-config --cflags $L) \
    record/record.c build/capture.c build/source.c build/toplevel.c build/dmabuf.c -o build/pacific-record $(pkg-config --libs $L)
