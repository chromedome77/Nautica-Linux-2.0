#!/usr/bin/bash
# Final distribution uses the same pinned files as the build.
set -euo pipefail
here=$(dirname "$(realpath "$0")")
from=$1
dest="$2/Support packages"
mkdir -p "$dest"
mapfile -t pins < <(grep -E '^(gtklock|gtk-session-lock|swayidle|libvterm|librsvg2-tools|swaybg|python3-(numpy|pywayland|defusedxml))-[0-9]' "$here/fedora-packages.txt")
[[ ${#pins[@]} == 9 ]] || { echo "Expected nine Fedora runtime packages" >&2; exit 1; }
for pin in "${pins[@]}"; do
    rpmkeys --checksig "$from/$pin.rpm" | grep -q 'digests signatures OK'
    install -m644 "$from/$pin.rpm" "$dest/"
done
font=${NAUTICA_INTER_FONT:-"$here/../Dist/Support packages/inter-font.tar.zst"}
echo "68e767c119f6971d6d9790b85b65fe476490da3f6891204e9f46f2b4b9a051d1  $font" | sha256sum --quiet -c -
install -m644 "$font" "$dest/inter-font.tar.zst"
