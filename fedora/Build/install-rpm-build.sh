#!/usr/bin/bash
set -eu
export PATH=/usr/bin
if [[ ! -t 0 || ! -t 1 || ! -t 2 ]] || [[ $(ps -o tpgid= -p "$$") != "$(ps -o pgid= -p "$$")" ]]; then
    echo 'Run ./install-rpm-build.sh in a foreground terminal.' >&2
    exit 1
fi
exec sudo -k -- /usr/bin/dnf5 install rpm-build
