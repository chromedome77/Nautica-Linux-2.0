#!/usr/bin/bash
# Two disks, two boots. Never attach a host device, host home, network or existing VM.
set -euo pipefail
export PATH=/usr/bin
here=$(dirname "$(realpath "$0")")
export VM_KERNEL=${VM_KERNEL:-/boot/vmlinuz-7.3.11-300.fc45.x86_64}
if [[ ! -r $VM_KERNEL ]]; then export VM_KERNEL="/boot/vmlinuz-$(uname -r)"; fi
[[ $EUID != 0 && -r $VM_KERNEL && -w /dev/kvm ]] || exit 1
work=$(mktemp -d)
trap 'chmod -R u+w "$work"; rm -rf -- "$work"' EXIT
cd "$work"
sed '/^du -sh /,$d' "$here/prepare.sh" >prepare.sh
bash prepare.sh
bash "$here/reboot-disks.sh"
python3 -IB "$here/reboot-test.py" "$@"
