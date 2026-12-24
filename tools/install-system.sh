#!/bin/bash
# Installs Pacific-Native for the whole computer, so that the login screen starts the same version as the Dock.
# Takes the package that belongs to native/PKGBUILD.
cd "$(dirname "$(readlink -f "$0")")/.." || exit 1
version=$(sed -n 's/^pkgver=//p' native/PKGBUILD)-$(sed -n 's/^pkgrel=//p' native/PKGBUILD)
new=pacific-native-$version-x86_64.pkg.tar.zst; result=Packages/install-result; rm -f "$result"
if grep -q '^NoNewPrivs:[[:space:]]*1' /proc/self/status; then
    echo "This terminal belongs to the Claude app, which can't ask for your password. Please double-click “Update Pacific-Native” on the desktop."; exit 1
fi
cd Packages && [[ -s $new && -s $new.sha256 ]] || { echo "  $new is missing. Nothing has changed."; exit 1; }
now=$(pacman -Q pacific-native 2> /dev/null | cut -d' ' -f2)
if [[ $now == "$version" ]]; then echo "  Pacific-Native $version is installed already."; echo "0 pacific-native $now" > install-result; exit 0; fi
if [[ -n $now && $(vercmp "$now" "$version") -gt 0 ]]; then echo "  A newer version ($now) is installed already. Nothing has changed."; exit 0; fi
old=$(find ~/Desktop -maxdepth 5 -name "pacific-native-$now-x86_64.pkg.tar.zst" 2> /dev/null | head -n 1)
cat <<T

  Update Pacific-Native for the whole computer: ${now:-not installed} to $version

  What:   When you choose Pacific-Native on the login screen, it starts this
          version, and no longer the old $now.
          If the graphics card can't draw it, it starts with safe graphics.
  Runs:   sudo pacman -U $new
  After:  Nothing closes now. The other desktops stay as they are.
  Back:   Choose Pacific or GNOME on the login screen.
          The old version again: sudo pacman -U ${old:-(its package)}

T
read -rp "  Press Return to go on, or close this window to cancel. " || exit 1
sha256sum --check "$new.sha256" && sudo -p "  Your password: " pacman -U "$new"
code=$?; now=$(pacman -Q pacific-native 2>&1); echo "$code $now" > install-result
[[ $code == 0 ]] && echo "  Installed: $now" || echo "  Not installed. Nothing has changed."
