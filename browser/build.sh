#!/bin/sh
# Local Arch package. Build only, without installing anything.
# CEF names the folder of the package cef, if it isn't installed, for example where it was unpacked.
set -eu
cd "$(dirname "$0")/package"
export PKGDEST="$(realpath ../../Packages)"
export BUILDDIR="$(mktemp -d)"
trap 'rmdir "$BUILDDIR" 2>/dev/null || true' EXIT
makepkg --force --clean ${CEF:+--nodeps}
cd "$PKGDEST"
pkg="$(basename "$(cd "$OLDPWD" && makepkg --packagelist)")"
sha256sum "$pkg" > "$pkg.sha256"
sha256sum --check "$pkg.sha256"
