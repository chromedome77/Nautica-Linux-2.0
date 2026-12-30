#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
( cd overlay; find . -print0 | cpio --quiet -0 -o -H newc -R 0:0 ) >overlay.cpio
cat overlay.cpio fedora.zst >test.img
timeout 90s qemu-system-x86_64 -no-user-config -nodefaults -machine q35,accel=kvm -cpu host -m 6144 -smp 4 -nic none -display none -serial stdio -monitor none -no-reboot -kernel "$VM_KERNEL" -append "console=ttyS0 quiet loglevel=3 panic=2 rdinit=/init" -initrd test.img >console.log 2>&1 || { tail -20 console.log; exit 1; }
tail -20 console.log
grep -q 'VM TEST PASSED' console.log
