#!/usr/bin/bash
# User-only, opt-in. Does not manage the existing administrator update policy.
set -eu
shopt -s nullglob
if (( $# > 1 )) || [[ ${1:-} != "" && $1 != --manual ]]; then
    echo "Usage: install.sh [--manual]" >&2
    exit 1
fi
cd -- "$(dirname -- "$(realpath -- "$0")")"
lib="$HOME/.local/lib/pacific-patch-review"
units="$HOME/.config/systemd/user"
install -d -m700 "$lib"
mkdir -p "$units" "$HOME/.local/bin"
for part in core ai; do install -d -m700 "$lib/host/$part"; install -m600 -t "$lib/host/$part" ../host/$part/*.{n$part,py}; done
install -d -m700 "$lib/host/system"
install -m600 -t "$lib/host/system" ../host/system/{governor,process_devices}.nsys
install -m600 ../naut.py "$lib/"
install -m600 assessment.json "$lib/"
install -m700 review.py "$lib/review.py"
ln -sfn "$lib/review.py" "$HOME/.local/bin/pacific-patches"
if [[ ${1:-} == --manual ]]; then exit 0; fi
install -m644 pacific-patch-review.{timer,service} "$units/"
# Install the same per-user dependency on disk when the manager is offline.
mkdir -p "$units/timers.target.wants"
ln -sfn ../pacific-patch-review.timer "$units/timers.target.wants/pacific-patch-review.timer"
if systemctl --user daemon-reload && systemctl --user restart pacific-patch-review.timer; then
    systemctl --user list-timers --all pacific-patch-review.timer
else
    echo 'Enabled for the next user manager start. Could not start the timer in this session.' >&2
    exit 2
fi
