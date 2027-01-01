#!/bin/bash
cd "$(dirname "$0")/.."
set -eu
ulimit -c 0
root="$PWD"
temp=$(mktemp -d); trap 'rm -rf "$temp"' EXIT
export PYTHONDONTWRITEBYTECODE=1
for app in Pawprint "Letterpress Lane" Tidefetch;do
 case "$app" in Pawprint) suite=test_puzzles.py;; "Letterpress Lane") suite=test_game.py;; Tidefetch) suite=test_readings.py;; esac
 echo "$app"
 PYTHONPATH="$root/$app/$app.app/Contents/Resources" python3 -B -m unittest discover -s "$app/Tests" -p "$suite"
done
python3 -IB sdk/PacificApp/Tests/test_controls.py
(cd chatgpt-swift/Engine;sha256sum -c ../engine.sha256)
for key in PlistExplorer Roller Installer;do
  case "$key" in
    PlistExplorer) app="Plist Explorer";libs="-lplist-2.0 $(pkg-config --cflags --libs libxml-2.0)";;
    Roller) app=Roller;libs=-larchive;;
    Installer) app="Pacific Installer";libs=-larchive;;
  esac
  dest="$temp/$app.app/Contents"
  mkdir -p "$dest/Helpers"
  cp "desktop-apps/$key/Info.plist" "$dest"
  if [[ $key == PlistExplorer ]];then
    g++ -O1 -std=c++20 -Wall -Wextra -Werror desktop-apps/Core/plistexplorer.cpp $libs -lcrypto -o "$dest/Helpers/worker"
    python3 -IB desktop-apps/Tests/explorer.py "$temp"
  else
    CARGO_TARGET_DIR="$temp/target" desktop-apps/Core/build "${key,,}" "$dest/Helpers/worker"
  fi
done
python3 -IB desktop-apps/Tests/check.py "$temp"
echo "All checks passed"
