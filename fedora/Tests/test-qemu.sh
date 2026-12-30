#!/usr/bin/bash
set -euo pipefail
export PATH=/usr/bin
here=$(dirname "$(realpath "$0")")
export VM_KERNEL=${VM_KERNEL:-/boot/vmlinuz-7.3.11-300.fc45.x86_64}
if [[ ! -r "$VM_KERNEL" ]]; then export VM_KERNEL="/boot/vmlinuz-$(uname -r)"; fi
[[ $EUID != 0 && -r $VM_KERNEL && -w /dev/kvm ]] || { echo 'Use a regular account with KVM access and a readable Fedora kernel.' >&2; exit 1; }
work=$(mktemp -d)
trap 'chmod -R u+w "$work"; rm -rf -- "$work"' EXIT
cd "$work"
cp "$here"/{boot.sh,prepare.sh} .
mkdir overlay
cp -a "$here/../Dist" overlay/
install -m755 "$here/guest-init" overlay/init
bash prepare.sh
bash boot.sh
grep -q 'VM result 0' console.log
