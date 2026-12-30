#!/usr/bin/bash
# Offline desktop and opt-in first boot installation for Fedora 45 x86_64.
set -euo pipefail
export PATH=/usr/bin LC_ALL=C.UTF-8
unset PYTHONPATH LD_LIBRARY_PATH
umask 077
cd "$(dirname "$(realpath "$0")")"
fail() { printf 'Nautica: %s\n' "$*" >&2; exit 1; }
root="$HOME/.local/opt/nautica-linux-2.0"
app="$HOME/.local/share/applications/local.nautica.Desktop.desktop"
launcher="$HOME/.local/bin/nautica"
systemroot=/opt/nautica-linux-2.0
session=/usr/share/wayland-sessions/nautica.desktop
verify_system() {
    [[ -x $systemroot/start-session && -x $systemroot/usr/bin/pacific-native ]] || fail 'Session files are missing or not executable.'
    desktop-file-validate "$session"
    cmp "$session" "$systemroot/nautica.desktop"
    rpm -q --quiet gtk-session-lock gtklock swayidle || fail 'Check Fedora screen lock support.'
    "$systemroot/usr/bin/pacific-native-check" --root "$systemroot"
    python3 -IB app-access.py verify-system "$systemroot"
    python3 -IB check-apps.py "$systemroot/usr/lib/pacific-native"
    if [[ /etc/systemd/system/display-manager.service -ef /usr/lib/systemd/system/pacific-login.service ]]; then
        /usr/libexec/pacific-login/pacific-login --check | grep -Eq '^desktops: Nautica Desktop(,|$)' || fail 'Check Pacific Login order before signing out.'
    fi
}
login_help() {
    printf '%s\n' '  Save your work, then sign out when ready.' \
        '  Select Nautica Desktop in Pacific Login, or Nautica Linux 2.0 elsewhere.' \
        '  To switch back, select your previous desktop at login.'
}
cmd=${1:-check}
usage() {
    cat <<'HELP'
Nautica Linux 2.0    /    Fedora 45
  menu                 Keyboard menu
  repl                 Interactive shell. Try access-status, check or help.
  access               Enable account permissions for verified Linux apps,
                       Terminal, Codex and Claude. Updates installed copies.
  access-status        Check installed launch services and your preference
  access-off           Stop using account defaults for new Nautica sessions
  check                Verify the offline kit without installing
  install              Install or repair this user's windowed Nautica
  verify               Check the current per-user installation
  test [file.png]      Render a private test frame
  now                  Install or repair the system login and app defaults
  verify-system        Check the installed system session without sudo
  reboot interactive   Queue guided installation with existing accounts
  reboot auto          Queue unattended installation and guided admin setup
  status               Inspect pending setup and GRUB
  cancel               Cancel a pending or interrupted installation
  finish               Resume admin onboarding with sudo
  refresh              Refresh the Nautica and SOS entries after kernel updates

Both reboot modes leave the actual restart to you. Keep the automatic
owner code private. Choose Nautica SOS in GRUB for a Fedora text login.
HELP
}
case "$cmd" in
    -h|--help|help) usage; exit;;
    check|verify|install|test|menu|repl|status|cancel|finish|refresh|now|verify-system|access|access-status|access-off) ;;
    reboot) [[ $# == 2 && ( $2 == auto || $2 == interactive ) ]] || { usage; exit 2; };;
    image) [[ $# == 2 && $2 == /* && ! -e $2 ]] || fail 'Supply an unused absolute image path.';;
    *) usage; exit 2;;
esac
[[ $EUID != 0 && $(uname -m) == x86_64 && $(rpm -E '%fedora') == 45 ]] || fail "Run as a regular user on Fedora 45 x86_64."
[[ $HOME == /* && $HOME != *'"'* && $HOME != *%* && $HOME != *$'\n'* ]] || fail 'Unsupported home path.'
sha256sum --quiet -c SHA256SUMS || fail 'The distribution is incomplete or has changed.'
if [[ $cmd == check || $cmd == now || $cmd == access || $cmd == reboot || $cmd == image ]]; then
    if [[ /etc/systemd/system/display-manager.service -ef /usr/lib/systemd/system/pacific-login.service ]]; then
        ./check-login.sh || fail "Pacific Login package or menu order failed verification."
    fi
fi
case "$cmd" in
    access|access-status|access-off)
        exec /usr/bin/python3 -IB ./app-access.py "$cmd";;
    menu|repl) exec /usr/bin/python3 -IB ./setup-menu.py "$cmd";;
    verify-system)
        verify_system
        echo 'Nautica system session verified.'
        exit 0;;
    now)
        [[ -t 0 && -t 1 ]] || fail 'Run ./nautica_setup.sh --now to open the progress window.'
        printf '\033[2J\033[H\n\033[1;36m  N A U T I C A     /     Linux 2.0\033[0m     ·     Fedora 45\n\n'
        if [[ -e $systemroot || -L $systemroot || -e $session || -L $session ]]; then
            [[ -x $systemroot/start-session && -f $session ]] || fail 'Incomplete system installation. Preserving existing files.'
            echo '  Applying Nautica launch fixes and Pacific Login ordering. Saved choices stay in place.'
            python3 -IB app-access.py repair
            verify_system
            printf '\n  Nautica is up to date and verified.\n\n'
            login_help
            exit 0
        fi
        printf '%s\n' '  Install a separate desktop with your existing account.' \
            '  Your current desktop stays open. No automatic restart.' \
            '  Adds the Nautica and SOS boot entries and screen lock tools.' \
            '  The default Fedora boot and current login manager stay in place.' ''
        python3 -IB setup.py --prepare
        work=$(mktemp -d)
        trap 'rm -rf -- "$work"' EXIT
        printf '  Checking the offline packages and building the desktop image …\n'
        if ! ./Install.sh image "$work/runtime.tar" >"$work/check" 2>&1; then
            cat "$work/check" >&2
            fail 'Offline checks failed. Installation stopped.'
        fi
        fingerprint=$(sha256sum "$work/runtime.tar")
        printf '\033[1;36m  ████░░░░░░░░░░░░░░░░░░░░  1/6\033[0m   Offline packages and desktop verified\n\n'
        printf '  Authorize installation in this window. Typing stays hidden.\n'
        sudo -k -- /usr/bin/python3 -IB "$PWD/boot.py" queue now "$work/runtime.tar" "${fingerprint%% *}"
        if [[ -d $root ]]; then python3 -IB app-access.py repair-user; fi
        verify_system
        printf '\033[1;36m  ████████████████████████  6/6\033[0m   Nautica installed and verified\n\n'
        login_help
        exit 0;;
    status|cancel|finish|refresh)
        [[ -t 0 && -t 1 ]] || fail 'Run this command from a terminal.'
        exec sudo -k -- /usr/bin/python3 -IB "$PWD/boot.py" "$cmd";;
    reboot)
        [[ -t 0 && -t 1 ]] || fail 'Use a local interactive terminal.'
        echo 'Next boot will add a Nautica session and missing Fedora screen lock packages.'
        echo 'Existing logins are preserved. No automatic restart.'
        python3 -IB setup.py --prepare
        systemd-analyze verify "$PWD/nautica-firstboot.service"
        ;;
esac
if [[ $cmd == test ]]; then
    exec /usr/bin/python3 -IB ./test-installed.py "${@:2}"
fi
for tool in rpmkeys rpm2cpio cpio tar zstd python3 desktop-file-validate bwrap grim labwc foot dbus-run-session wayland-info; do
    command -v "$tool" >/dev/null || fail "Missing host program $tool"
done
[[ -r /usr/share/X11/xkb/rules/evdev ]] || fail "Install xkeyboard-config for Wayland keyboard support."
[[ -r /usr/lib64/flexiblas/libflexiblas_fallback_lapack.so ]] || fail "Install flexiblas-netlib for the Fedora NumPy runtime."
python3 -IB -c 'import sys,gi,cairo,PIL; assert sys.version_info[:2]==(3,15)'
rpms=("Support packages"/{nautica-windowserver-*,libvterm-[0-9]*,python3-pywayland-*,python3-defusedxml-*,python3-numpy-[0-9]*,librsvg2-tools-*,swaybg-*}.rpm)
[[ ${#rpms[@]} == 7 ]] || fail 'Expected seven pinned support RPMs.'
for file in "${rpms[@]}"; do
    grep -Fq "  $file" SHA256SUMS || fail "Unexpected package $file"
    case "${file##*/}" in
        nautica-windowserver-*) rpmkeys --checksig --nosignature "$file" | grep -q 'digests OK' || fail "Bad local RPM digest";;
        *) rpmkeys --checksig "$file" | grep -q 'digests signatures OK' || fail "Untrusted Fedora file $file";;
    esac
done
printf '%s\n' 'Verified the distribution, six Fedora signatures and the local window server digest.'
if [[ $cmd == verify ]]; then
    "$launcher" check
    python3 -IB app-access.py verify "$root"
    python3 -IB check-apps.py "$root/usr/lib/pacific-native"
    desktop-file-validate "$app"
    echo 'Installed files checked.'
    exit
fi
if [[ $cmd == install ]]; then
    if [[ -d $root && -x $launcher && -f $app ]]; then
        cmp -s nautica "$launcher" || fail 'Preserving a different windowed launcher.'
        [[ $HOME == "$(python3 -IB -c 'import pwd,os; print(pwd.getpwuid(os.getuid()).pw_dir)')" ]] || fail 'Use the installed account for repairs.'
        python3 -IB app-access.py repair-user
        exec ./Install.sh verify
    fi
    mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" "$(dirname "$app")"
    for file in "$app" "$launcher" "$root"; do
        [[ ! -e "$file" && ! -L "$file" ]] || fail "Already exists. Preserving $file"
    done
    work=$(mktemp -d "$HOME/.local/opt/.nautica.XXXXXXXX")
else
    work=$(mktemp -d)
fi
trap 'rm -rf -- "$work"' EXIT
mkdir "$work"/{image,pkgs}
tar --no-same-owner --zstd -xf Nautica-0.5.0-171.2.fc45.tar.zst -C "$work/image"
for rpmfile in "${rpms[@]}"; do
    rpm2cpio "$rpmfile" | (cd "$work/pkgs" && cpio --quiet -idm --no-absolute-filenames)
done
src="$work/pkgs/usr"
lib="$work/image/usr/lib/pacific-native"
tar --no-same-owner --zstd -xf "Support packages/inter-font.tar.zst" -C "$work/image/usr/share"
# Older Fedora installations may have no Inter collection at the Swift bridge path.
python3 -IB - "$lib/host/core/isolation.ncore" <<'PYFONT'
from pathlib import Path
import sys
p=Path(sys.argv[1])
s=p.read_text()
needle='    args = namespace(env, display(), guest=False)\n'
assert s.count(needle) == 1
p.write_text(s.replace(needle,needle+'''    if not Path("/usr/share/fonts/inter/Inter.ttc").is_file():
        args += ["--ro-bind", str(HERE.parents[1]/"share/fonts"), "/usr/share/fonts"]
'''))
PYFONT
install -Dm755 "$src/libexec/nautica-linux-2.0/labwc" "$lib/windowserver/labwc"
install -m755 "$src/lib64/libvterm.so.0" "$lib/libvterm.so.0"
install -Dm755 -t "$lib/support" "$src/bin/"{rsvg-convert,swaybg}
cp -a "$src/lib64/python3.15/site-packages/"{numpy,pywayland} "$src/lib/python3.15/site-packages/defusedxml" "$lib/"
cp -a "$src/share/licenses/." "$work/image/usr/share/licenses/"
cp -a "$src/share/doc/nautica-windowserver" "$work/image/usr/share/doc/"
chmod 755 "$lib/GnomeDisplay.so" "$lib/libpacific-pcm.so"
python3 -IB app-access.py stage "$work/image"
for program in "$lib/"{PacificNative,windowserver/labwc,pacific-video,pacific-mp3,pacific-native-accessibility,GnomeDisplay.so,libpacific-pcm.so,support/swaybg,support/rsvg-convert}; do
    deps=$(LD_LIBRARY_PATH="$lib" ldd "$program")
    if [[ $cmd == reboot ]] && grep -q 'not found' <<< "$deps"; then
        mapfile -t files < <(sed -nE 's@^[[:space:]]*([a-zA-Z0-9_.+-]+) => not found.*@/usr/lib64/\1@p' <<< "$deps" | sort -u)
        if (( ${#files[@]} )); then
            sudo -k -- /usr/bin/dnf5 install "${files[@]}"
            deps=$(LD_LIBRARY_PATH="$lib" ldd "$program")
        fi
    fi
    if grep -q 'not found' <<< "$deps"; then echo "$deps" >&2; fail "Missing libraries for $program"; fi
done
"$lib/windowserver/labwc" --version
"$lib/support/swaybg" --version
"$lib/support/rsvg-convert" --version
"$work/image/usr/bin/pacific-native-check" --root "$work/image"
python3 -IB check-apps.py "$lib"
cat > "$work/local.nautica.Desktop.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Nautica Linux 2.0
Comment=Open the Nautica OS Native desktop in a separate Wayland window
Exec="$launcher" window --software
Icon=$root/usr/lib/pacific-native/icons/portal.png
Categories=System;
Terminal=false
StartupNotify=false
Keywords=Pacific;Desktop;Nautica;
DESKTOP
desktop-file-validate "$work/local.nautica.Desktop.desktop"
if [[ $cmd == reboot || $cmd == image || $cmd == check ]]; then
    lockpkgs=("Support packages"/{gtklock-[0-9]*,gtk-session-lock-[0-9]*,swayidle-[0-9]*}.rpm)
    for pkg in "${lockpkgs[@]}"; do
        grep -Fq "  $pkg" SHA256SUMS || fail "Unexpected package $pkg"
        rpmkeys --checksig "$pkg" | grep -q 'digests signatures OK' || fail "Bad Fedora signature for $pkg"
    done
    desktop-file-validate nautica.desktop
    echo 'Checked the login session and all three signed Fedora screen-lock packages.'
fi
if [[ $cmd == reboot || $cmd == image ]]; then
    if [[ $cmd == image ]]; then
        python3 -IB boot.py pack "$work/image" "$2"
        exit
    fi
    archive=$(realpath "$work")/runtime.tar
    python3 -IB boot.py pack "$work/image" "$archive"
    fingerprint=$(sha256sum "$archive")
    sudo -k -- /usr/bin/python3 -IB "$PWD/boot.py" queue "$2" "$archive" "${fingerprint%% *}"
    exit
fi
if [[ $cmd == check ]]; then
    echo 'Offline staging passed. Run ./nautica_setup.sh for the installation options.'
    exit
fi
mv -T --no-clobber "$work/image" "$root"
[[ ! -d "$work/image" ]] || fail "Another installation already exists."
install -m755 nautica "$launcher"
install -m644 "$work/local.nautica.Desktop.desktop" "$app"
"$launcher" check
printf '%s\n' 'Installed Nautica Linux 2.0. Try nautica window --software or ./Install.sh test.'
