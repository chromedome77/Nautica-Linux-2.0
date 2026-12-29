#!/bin/sh
# Builds and starts the helper for this account. "install.sh --remove" takes it away again.
set -eu
cd "$(dirname "$0")"
unit="$HOME/.config/systemd/user/citrix-black-guard.service"; program="$HOME/.local/bin/citrix-black-guard"
if [ "${1:-}" = --remove ]; then
    systemctl --user disable --now citrix-black-guard.service || true
    rm -f "$unit" "$program"; systemctl --user daemon-reload; exit 0
fi
mkdir -p "$HOME/.local/bin" "$(dirname "$unit")"
new="$(mktemp "$HOME/.local/bin/.guard.XXXXXX")"; trap 'rm -f "$new"' EXIT
cc -std=gnu17 -O2 -Wall -Wextra -Wformat-truncation=0 -D_FORTIFY_SOURCE=3 -fstack-protector-strong -fPIE -pie \
   -Wl,-z,relro,-z,now -o "$new" guard.c -lxcb -lxcb-randr -lxcb-res
chmod 755 "$new"; mv "$new" "$program"
install -m644 citrix-black-guard.service "$unit"
systemctl --user daemon-reload; systemctl --user enable citrix-black-guard.service; systemctl --user restart citrix-black-guard.service
