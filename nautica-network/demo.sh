#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
bin=$(realpath -- "${CARGO_TARGET_DIR:-target}/release")
dir=$(mktemp -d)
cleanup() {
    if [[ -n ${daemon:-} ]]; then
        kill "$daemon" 2>/dev/null || :
        wait "$daemon" 2>/dev/null || :
    fi
    rm -f -- "$dir/control"
    rmdir -- "$dir"
}
trap cleanup EXIT
trap 'exit 130' INT TERM
"$bin/nautica-networkd" --lab "$dir/control" &
daemon=$!
for ((i=0; i<100; i++)); do
    [[ -S "$dir/control" ]] && break
    kill -0 "$daemon" 2>/dev/null || { wait "$daemon"; exit 1; }
    sleep 0.05
done
[[ -S "$dir/control" ]] || { echo 'Lab startup timed out.' >&2; exit 1; }
network_lab() { "$bin/nmcli" --socket "$dir/control" "$@"; }
network_lab connection add type ethernet ifname lab0 con-name Lagoon \
    ipv4.method manual ipv4.addresses 192.0.2.31/24 ipv4.gateway 192.0.2.1 ipv6.addresses 2001:db8::31/64
network_lab connection up Lagoon
network_lab device status
network_lab diagnose
"$bin/nm-online" --socket "$dir/control" -t 2
resolve_lab() { "$bin/resolvectl" --socket "$dir/control" "$@"; }
resolve_lab explain link.nautica.test
resolve_lab query link.nautica.test
resolve_lab query link.nautica.test AAAA
resolve_lab explain outside.invalid
network_lab connection down Lagoon
network_lab connection delete Lagoon
