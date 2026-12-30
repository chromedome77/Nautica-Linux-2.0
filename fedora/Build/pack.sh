#!/usr/bin/bash
set -euo pipefail
archive=$(mktemp)
trap 'rm -f -- "$archive"' EXIT
tar -C stage --exclude='*/__pycache__' --exclude='*.pyc' \
 --exclude='usr/lib/pacific-native/numpy' --exclude='usr/lib/pacific-native/pywayland' \
 --exclude='usr/lib/pacific-native/defusedxml' --exclude='usr/lib/pacific-native/libvterm.so.0' \
 --exclude='usr/lib/pacific-native/support' --exclude='usr/lib/pacific-native/windowserver/labwc' \
 --exclude='usr/share/licenses/libvterm' --exclude='usr/share/licenses/python3-*' \
 -cf "$archive" usr
# Only the two compatibility fixes. The remainder comes from the signed Fedora RPM.
tar -C stage -rf "$archive" usr/lib/pacific-native/pywayland/{dispatcher,protocol_core/message}.py
zstd <"$archive" -T4 -8 -q -f -o "$1/Nautica-0.5.0-171.2.fc45.tar.zst"
