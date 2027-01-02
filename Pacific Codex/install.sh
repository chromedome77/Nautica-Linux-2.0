#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
account="/nautica/Users/$(id -un)"
if [[ ! -d "$account" || ! -O "$account" || -L "$account" ]]; then account="$HOME"; fi
prefix="$account/.local"
dest="$prefix/lib/pacific-codex"
mkdir -p "$account/Desktop" "$dest" "$prefix/bin" "$prefix/share/applications"
install -m755 Build/PacificCodex "$dest/PacificCodex.new"
mv -T "$dest/PacificCodex.new" "$dest/PacificCodex"
rsvg-convert -w 256 -h 256 Icon.svg > "$dest/icon.png"
ln -sfn "$dest/PacificCodex" "$prefix/bin/pacific-codex"
cat > "$prefix/share/applications/local.swift.PacificCodex.desktop" <<LAUNCHER
[Desktop Entry]
Name=Pacific Codex
Type=Application
Comment=Use Codex with the native Pacific Swift interface
Exec="$dest/PacificCodex"
TryExec=$dest/PacificCodex
StartupWMClass=local.swift.PacificCodex
Icon=$dest/icon.png
Terminal=false
Categories=Development;
Keywords=OpenAI;Swift;Chat;
LAUNCHER
desktop-file-validate "$prefix/share/applications/local.swift.PacificCodex.desktop"
install -m755 "$prefix/share/applications/local.swift.PacificCodex.desktop" "$account/Desktop/Pacific Codex.desktop"
update-desktop-database "$prefix/share/applications"
