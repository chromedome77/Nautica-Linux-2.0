#!/bin/bash
set -euo pipefail
base=$PWD
export srcdir=$PWD pkgdir=$PWD/stage
source ./env
cd native
startdir=$PWD
# Stage the project without using Arch's installer on Fedora.
sed -e '/install .*"\$srcdir\/bin\/pasta"/d' -e '/transport\/usr\/share\/licenses\/passt/d' \
    -e 's@/usr/share/licenses/spdx/GPL-{2.0-only,3.0-only,3.0-or-later}.txt@/usr/share/licenses/usbutils/GPL-2.0-only.txt /usr/share/licenses/pacific-native/GPL-3.0-*.txt@' \
    -e 's/ln -s /ln -sf /g' PKGBUILD > "$base/recipe"
source "$base/recipe"
package
dest=$pkgdir/usr/lib/pacific-native
# Use Fedora's loader and bind only additional runtime files into the private desktop.
sed -i 's@"usr/lib", "/lib64"@"usr/lib64", "/lib64"@;s@^    for name in ("PacificNative", "icons"):@    args += ["--ro-bind",str(HERE/"libvterm.so.0"),MOUNT+"/runtime/libvterm.so.0", "--setenv","LD_LIBRARY_PATH",MOUNT+"/runtime", "--ro-bind",str(HERE/"share"),MOUNT+"/share","--setenv","XDG_DATA_DIRS",MOUNT+"/share:/usr/share"]\n    for name in ("PacificNative", "icons"):@' "$dest/host/core/isolation.ncore"
sed -i 's@/usr/lib/ld-linux@/usr/lib64/ld-linux@g;s@/usr/lib/glycin-loaders@/usr/libexec/glycin-loaders@g' "$dest/host/core/restrict.ncore"
install -m755 "$D/lib64/libvterm.so.0" "$dest/libvterm.so.0"
# The native renderer already sees this private share read-only, even on
# installations where only the bundled Inter collection is mounted.
install -m644 -t "$dest/share" "$D"/share/fonts/jetbrains-mono-fonts/JetBrainsMono-{Regular,Bold}.otf
install -m644 "$D/share/licenses/jetbrains-mono-fonts/OFL.txt" "$dest/share/JetBrainsMono-OFL.txt"
for mod in "$D"/lib*/python3.15/site-packages/{numpy,pywayland,defusedxml}; do
    if [[ -d $mod ]]; then cp -a "$mod" "$dest/"; fi
done
cp -a "$D"/share/licenses/{libvterm,python3-numpy,python3-pywayland} "$pkgdir/usr/share/licenses/"
python3 -IB "$base/fedora-runtime.py" "$dest"
git -C "$dest" apply --no-index --whitespace=error "$base/app-access.patch" "$base/window-tracking.patch"
"$pkgdir/usr/bin/pacific-native-check" --root "$pkgdir"
