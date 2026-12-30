#!/usr/bin/bash
# No host filesystem shares, network device or persistent disk.
set -euo pipefail
export PATH=/usr/bin
here=$(dirname "$(realpath "$0")")
kernel=${VM_KERNEL:-/boot/vmlinuz-$(uname -r)}
[[ $EUID != 0 && -r $kernel && -x /usr/bin/firefox ]] || exit 1
work=$(mktemp -d)
trap 'chmod -R u+w "$work"; rm -rf -- "$work"' EXIT
cd "$work"
cp "$here/prepare.sh" .
bash prepare.sh
"$here/../Install.sh" image "$work/runtime.tar"
mkdir -p overlay/{opt/nautica-linux-2.0,usr/{lib64,bin}}
tar --no-same-owner -xf runtime.tar -C overlay/opt/nautica-linux-2.0
cp -a /usr/lib64/{firefox,gvfs} overlay/usr/lib64/
cp /usr/bin/{firefox,ip} overlay/usr/bin/
install -m644 "$here/../Dist/"{app-access.py,boot.py,Nautica-*.tar.zst} overlay/
cp "$here/"{access-guest.py,test-session.py} overlay/
install -m755 "$here/access-init" overlay/init
touch overlay/nautica-test-disk
(cd overlay && find . -print0 | cpio --quiet -o -0 -H newc -R 0:0) | zstd -q -1 -T4 -o overlay.zst
cat fedora.zst overlay.zst >test.img
cpu=max accel=tcg
if [[ -w /dev/kvm ]]; then cpu=host accel=kvm; fi
timeout 400s qemu-system-x86_64 -no-user-config -nodefaults -machine "q35,accel=$accel" -cpu "$cpu" -m 6144 -smp 2 \
    -nic none -display none -serial stdio -monitor none -no-reboot -kernel "$kernel" \
    -append "console=ttyS0 quiet loglevel=3 panic=2 rdinit=/init" -initrd test.img >console.log 2>&1 || { tail -30 console.log; exit 1; }
tail -25 console.log
grep -q 'Access VM result 0' console.log
