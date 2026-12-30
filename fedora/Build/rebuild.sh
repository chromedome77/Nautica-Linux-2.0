#!/usr/bin/bash
# Recreate an offline installation directory. Never touches a live session.
set -euo pipefail
export LC_ALL=C.UTF-8
here=$(dirname "$(realpath "$0")")
repo=${NAUTICA_REPO:-"$(realpath "$here/../..")"}
revision=05fd534a4be99a9d93f2c8b4eaa7ae6531abc9b6
for name in NAUTICA_LABWC_SOURCE NAUTICA_INTER_FONT NAUTICA_RPMS PACIFIC_LOGIN_SRC; do
    if [[ -n ${!name:-} ]]; then
        input=$(realpath -e "${!name}")
        export "$name=$input"
    fi
done
repo=$(realpath -e "$repo")
if [[ -n ${1:-} ]]; then
  output=$(realpath -m "$1")
  mkdir "$output"
else
  output=$(mktemp -d "$HOME/Downloads/Nautica-rebuild.XXXXXXXX")
fi
cache=${NAUTICA_RPMS:-}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
mkdir -p dev rpms bin rpm/{SOURCES,BUILD,RPMS,SRPMS,SPECS} fedora
if git -C "$repo" cat-file -e "$revision^{commit}" 2>/dev/null; then
    git -C "$repo" archive "$revision" -- native assets tools | tar -xf -
else
    echo "Use a Git checkout containing $revision or set NAUTICA_REPO." >&2
    exit 1
fi
mapfile -t packages <"$here/fedora-packages.txt"
if [[ -n $cache ]]; then
  for name in "${packages[@]}"; do cp "$cache/$name.rpm" rpms/; done
else
  dnf5 --repo=fedora --repo=updates download --destdir="$work/rpms" "${packages[@]}"
fi
bash "$here/unpack" rpms/*.rpm
cp "$here"/{env,fedora-runtime.py,app-access.patch,window-tracking.patch} .
cp "$here"/nautica-windowserver.spec fedora/
# Use the login project's own packaging environment, before staging RPM macros.
bash "$here/build-login.sh" "$output/Dist/Support packages"
source ./env
export SWIFTC=$(command -v swiftc)
git apply --no-index --whitespace=nowarn "$here/fedora.patch"
# The RPM spec verifies the same upstream digest for either source.
if [[ -n ${NAUTICA_LABWC_SOURCE:-} ]]; then
    cp -- "$NAUTICA_LABWC_SOURCE" labwc-0.20.3.tar.gz
else
    rpm2cpio "$here"/nautica-windowserver-*.src.rpm | cpio --quiet -id './labwc-0.20.3.tar.gz'
fi
test -f labwc-0.20.3.tar.gz
cp labwc-0.20.3.tar.gz rpm/SOURCES/
tar -C native/windowserver -czf rpm/SOURCES/nautica-patches.tar.gz panes.patch frames.patch file-drag.patch file-drag.c app-clipboard.patch app-clipboard.c README.md
bash "$here/build-rpm.sh"
rpm2cpio rpm/RPMS/x86_64/*.rpm | cpio --quiet -id './usr/libexec/nautica-linux-2.0/labwc'
install -m755 usr/libexec/nautica-linux-2.0/labwc native/windowserver/labwc
bash native/build.sh "$PWD/bin"
bash "$here/prepare-stage.sh"
mkdir -p "$output/Dist/Support packages" "$output/Build"
cp "$here"/../Dist/{nautica_setup.sh,setup.py,Install.sh,nautica,install-rpm-build.sh,test-installed.py,check-apps.py,boot.py,setup-menu.py,nautica-firstboot.service,start-session,nautica.desktop,app-access.py,check-login.sh} "$output/Dist/"
cp rpm/RPMS/x86_64/*.rpm "$output/Dist/Support packages/"
bash "$here/stage-support.sh" "$PWD/rpms" "$output/Dist"
SWIFT_DIR="$SWIFTDIR" HEADERS="$HOME/.local/opt/pacific-swift-6.3.2/usr/include" /usr/share/doc/pacific-native/Swift/build.sh "$output/Dist/nautica-welcome" "$here/NauticaSetup.swift"
cp rpm/SRPMS/*.src.rpm "$output/Build/"
cp "$here/../Boot-setup.md" "$output/Dist/"
bash "$here/pack.sh" "$output/Dist"
cd "$output/Dist"
bash "$here/refresh-checksums.sh" "$PWD"
./Install.sh check
printf 'Verified offline installer in %s/Dist\n' "$output"
