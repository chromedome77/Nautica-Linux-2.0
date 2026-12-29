#!/bin/bash
# Compile the C++ API glue from the installed Arch CEF package. PacificWeb uses API 15800.
set -euo pipefail
mkdir -p .build/wrapper
find /usr/src/cef/libcef_dll -type f -name '*.cc' -print0 | xargs -0 -P 6 -n 1 bash -ec '
    dest=".build/wrapper/${1//\//_}.o"
    if [[ ! -f "$dest" || "$dest" -ot "$1" ]]; then
        g++ -std=c++20 -O1 -fPIC -fvisibility=hidden -fvisibility-inlines-hidden -fno-rtti \
            -fstack-protector-strong -DUSING_CEF_SHARED -DNDEBUG -DCEF_API_VERSION=15800 \
            -I/usr/include/cef -I/usr/src/cef -w -DWRAPPING_CEF_SHARED -c "$1" -o "$dest"
    fi
' wrapper
ar rcs .build/wrapper.a .build/wrapper/*.o
