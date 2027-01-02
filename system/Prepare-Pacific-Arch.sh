#!/usr/bin/bash -p
# From a trusted source checkout. No autologin, session edits or package removals.
set -euo pipefail
export PATH=/usr/bin LC_ALL=C
fail() { printf '%s\n' "$*" >&2; exit 1; }
(( EUID != 0 )) || fail 'Use an ordinary account. Privileged steps use sudo.'
[[ $(uname -m) == x86_64 && -f /etc/arch-release ]] || fail 'This setup targets Arch Linux x86_64.'
root=$(dirname "$(dirname "$(realpath "$0")")")
cd "$root/native"
[[ $# -le 1 ]] || fail 'Expected one mode.'
mode=${1:-check}
case "$mode" in plan|prerequisites|check|build|install|verify-login) ;; *)
    fail 'Modes are plan, prerequisites, check, build, install and verify-login.' ;;
esac
tty_check() {
    [[ -t 0 && -t 1 && -t 2 ]] || fail 'Run the administrative step from a foreground terminal.'
    command -v sudo >/dev/null || fail 'Ask the administrator to provide sudo first.'
    [[ $(ps -o tpgid= -p "$$") == "$(ps -o pgid= -p "$$")" ]] || fail 'Foreground terminal required.'
}
# Read dependencies from the package recipe, keeping optional guests optional.
metadata=$(makepkg --printsrcinfo)
mapfile -t packages < <(awk '$1=="depends" || $1=="makedepends" || $1=="checkdepends" {print $3}' <<< "$metadata")
(( ${#packages[@]} > 0 )) || fail 'No dependency metadata.'
version=$(awk '$1=="pkgver" {v=$3} $1=="pkgrel" {print v"-"$3}' <<<"$metadata")
[[ $version =~ ^[0-9]+([.][0-9]+)*-[0-9]+([.][0-9]+)?$ ]] || fail 'Invalid package version.'
support=(base-devel git curl gnupg libarchive ncurses libxml2-legacy libedit sqlite zlib icu clang
         wayland-utils wlr-randr python-dbus iproute2 meson ninja wlroots0.20 libsfdo)
check_namespace() {
    bwrap --unshare-user --unshare-pid --unshare-net --unshare-ipc --unshare-uts --die-with-parent \
        --new-session --cap-drop ALL --clearenv --ro-bind /usr /usr --symlink usr/lib /lib \
        --symlink usr/lib /lib64 --proc /proc --dev /dev -- /usr/bin/true ||
        fail 'User namespace check failed. Test from a normal host terminal. Keep your existing login.'
}
check_entry() {
    # DesktopNames is the display manager extension read by session selectors.
    grep -qxF 'DesktopNames=PacificNative;wlroots;' "$1" || fail 'Unexpected desktop name.'
    local tmp
    tmp=$(mktemp --suffix=.desktop)
    grep -vxF 'DesktopNames=PacificNative;wlroots;' "$1" >"$tmp"
    desktop-file-validate "$tmp"
    rm -f -- "$tmp"
}
verify_login() {
    local dir=/usr/lib/pacific-native entry=/usr/share/wayland-sessions/pacific-native.desktop
    [[ $(pacman -Q pacific-native) == "pacific-native $version" ]] || fail "Install pacific-native $version first."
    [[ -x /usr/bin/pacific-native && -x $dir/PacificNative ]] || fail 'Invalid login program.'
    [[ $(stat -c %u "$dir") = 0 && $(stat -c %u "$entry") = 0 ]] || fail 'Session files must be root owned.'
    pacman -Qk pacific-native
    check_entry "$entry"
    grep -Fx 'Exec=/usr/bin/pacific-native login' "$entry"
    cmp -s pacific-native-session.desktop "$entry" || fail 'Installed login entry differs from this release.'
    [[ -x /usr/bin/labwc && -f /usr/share/fonts/inter/Inter.ttc && -r $dir/labwc/rc.xml ]] || fail 'Missing compositor, font or bindings.'
    python3 -IB -c 'import xml.etree.ElementTree as e; import sys; e.parse(sys.argv[1])' "$dir/labwc/rc.xml"
    local libs
    libs=$(ldd "$dir/PacificNative") || fail "Cannot check linked libraries."
    if printf '%s\n' "$libs" | grep -E 'not found|lib(gtk|Qt[56]|adwaita|gdk-3|pacific[.])'; then
        fail 'Check Native libraries.'
    fi
    /usr/bin/pacific-native-check
    /usr/bin/pacific-native --help >/dev/null
    check_namespace
    echo 'The Native session is registered. Confirm graphics in the preview and keep a TTY available.'
}
if [[ $mode == verify-login ]]; then verify_login; exit; fi
if [[ $mode == plan || $mode == prerequisites ]]; then
    printf 'Arch packages for the Native build and runtime\n'
    printf ' %s' "${packages[@]}" "${support[@]}"
    printf '\nSelect the kernel, GPU driver and Vulkan driver for this computer separately.\n'
    [[ $mode == prerequisites ]] || exit 0
    tty_check
    echo 'pacman will offer a full Arch upgrade and prerequisite installation. Check the transaction.'
    sudo -k
    trap 'sudo -k' EXIT
    sudo -- /usr/bin/pacman -Syu --needed "${packages[@]}" "${support[@]}"
    exit
fi
pacman -T "${packages[@]}" "${support[@]}" || fail 'Missing packages above. Run prerequisites.'
[[ -r $HOME/Desktop/PacificKit/compositor/labwc-0.20.3.tar.gz ]] ||
    fail 'Missing labwc source archive. See docs/Native-install.md before building.'
for file in ../assets/Pacific.png ../assets/LumenOS-Wallpaper-{Dark,Light}.png \
            host/network/ufw_model.py Kit/Style/Style.swift panes.plist symbols/36/pk-lock.svg generators/window_lights.py \
            artwork/set-WhiteSur-finder.svg labwc/{rc.xml,environment,autostart,shutdown,menu.xml} \
            Info.plist /usr/share/fonts/inter/Inter.ttc; do
    [[ -r $file ]] || fail "Missing input $file"
done
pkg-config --exists wayland-client wayland-cursor wayland-egl egl glesv2 freetype2 libpng libturbojpeg xkbcommon libseccomp vterm harfbuzz libpipewire-0.3
python3 -IB -c 'import cairo, dbus, xml.etree.ElementTree as xml; xml.parse("labwc/rc.xml")'
check_entry pacific-native-session.desktop
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
compiler="$HOME/.local/share/pacific-swift/toolchain/usr/bin/swiftc"
if [[ -n "${SWIFTC:-}" ]]; then compiler="$SWIFTC"
elif [[ -x $compiler ]]; then export LD_LIBRARY_PATH="$HOME/.local/share/pacific-swift/compat"
else compiler=/usr/bin/swiftc
fi
[[ -x $compiler ]] || fail 'Run system/Prepare-Swift.sh first, or set SWIFTC to a full Swift 6 toolchain.'
"$compiler" --version
printf 'import FoundationEssentials\nprint("Static Swift ready")\n' > "$work/check.swift"
"$compiler" -static-stdlib "$work/check.swift" -o "$work/check"
"$work/check"
unset LD_LIBRARY_PATH
if [[ $mode == check ]]; then
    echo 'Build prerequisites present. Checking session namespaces.'
    check_namespace
    exit
fi
if [[ $mode == install ]]; then tty_check; check_namespace; fi
mkdir "$work/packages" "$work/build"
BUILDDIR="$work/build" PKGDEST="$work/packages" PKGEXT=.pkg.tar.zst makepkg --clean
archives=("$work/packages"/pacific-native-"$version"-x86_64.pkg.tar.*)
[[ ${#archives[@]} == 1 && -f "${archives[0]}" && ! -L "${archives[0]}" ]] || fail 'Expected a single Native archive.'
archive="${archives[0]}"
[[ $(pacman -Qp "$archive") == "pacific-native $version" ]] || fail 'Package identity mismatch.'
digest=$(sha256sum "$archive" | cut -d' ' -f1)
out="$root/Packages/from-source"
mkdir -p "$out"
install -m644 "$archive" "$out/"
printf '%s  %s\n' "$digest" "${archive##*/}" >"$work/checksum"
install -m644 "$work/checksum" "$out/${archive##*/}.sha256"
printf 'Built %s with SHA-256 %s\n' "$out/${archive##*/}" "$digest"
[[ $mode == install ]] || exit 0
if installed=$(pacman -Q pacific-native 2>/dev/null); then
    [[ $(vercmp "${installed#* }" "$version") != 1 ]] || fail 'Refusing to downgrade.'
fi
echo "Only Pacific-Native will be installed. Keep your current display manager and other sessions."
read -r -p 'Type INSTALL to proceed. ' answer
[[ $answer == INSTALL ]] || fail 'Cancelled.'
sudo -k
trap 'sudo -k; rm -rf -- "$work"' EXIT
stage=$(sudo -- /usr/bin/mktemp -d /var/cache/pacific-source-XXXXXXXX)
[[ $stage =~ ^/var/cache/pacific-source-[[:alnum:]]{8}$ ]] || fail 'Invalid staging directory.'
dest="$stage/${archive##*/}"
sudo -- /usr/bin/tee "$dest" < "$archive" >/dev/null
printf '%s  %s\n' "$digest" "$dest" | sudo -- /usr/bin/sha256sum --check --status -
sudo -- /usr/bin/pacman -U "$dest"
verify_login
