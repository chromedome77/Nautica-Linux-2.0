#!/usr/bin/bash
set -euo pipefail
here=$(dirname "$(realpath "$0")")
[[ $EUID != 0 && -f root/fedora-key && -f root/etc/passwd && -r $VM_KERNEL ]]
mkdir -p boot/{loader/entries,grub2} iso
cp "$VM_KERNEL" boot/vmlinuz-test
printf '' | cpio -o -H newc --quiet >boot/empty.img
cat > boot/loader/entries/fedora-test.conf <<'EOF'
title Fedora fixture
version 45
linux /vmlinuz-test
initrd /empty.img
options root=/dev/vdb rw console=ttyS0 earlyprintk=serial panic=1 loglevel=3 audit=0
grub_users $grub_users
grub_arg --unrestricted
grub_class fedora
EOF
grub2-editenv boot/grub2/grubenv create
grub2-editenv boot/grub2/grubenv set saved_entry=fedora-test
cat >boot/grub2/grub.cfg <<'EOF'
serial --speed=115200
terminal_output serial
function load_video { set gfxpayload=text; }
set timeout=1
load_env
if [ -n "$next_entry" ]; then
    set default="$next_entry"
    set next_entry=
    save_env next_entry
else
    set default="$saved_entry"
fi
echo "GRUB selecting $default"
insmod blscfg
blscfg
EOF
cat >embed.cfg <<'EOF'
search --label --set=root NauticaVM
set prefix=($root)/grub2
normal
EOF
grub2-script-check boot/grub2/grub.cfg
grub2-mkimage -d /usr/lib/grub/i386-pc -p /grub2 -O i386-pc-eltorito -o iso/grub.img -c embed.cfg \
    biosdisk ext2 part_msdos part_gpt search search_label normal linux gzio blscfg serial loadenv echo test configfile
xorriso -as mkisofs -quiet -b grub.img -no-emul-boot -boot-load-size 4 -boot-info-table -o grub.iso iso
if [[ ${NAUTICA_TEST_EFI:-0} == 1 ]]; then
    grub2-mkimage -d /usr/lib/grub/x86_64-efi -p /grub2 -O x86_64-efi -o BOOTX64.EFI -c embed.cfg \
        fat iso9660 ext2 part_msdos part_gpt search search_label normal linux gzio blscfg serial loadenv echo test configfile
    mkdir -p uefi
    truncate -s 12M uefi/efiboot.img
    mformat -i uefi/efiboot.img ::
    mmd -i uefi/efiboot.img ::/EFI ::/EFI/BOOT
    mcopy -i uefi/efiboot.img BOOTX64.EFI ::/EFI/BOOT/
    xorriso -as mkisofs -quiet -e efiboot.img -no-emul-boot -o grub.iso uefi
fi
cd root
mkdir -p boot etc/{systemd/system,default,pam.d,security,skel} usr/{local/libexec,lib/systemd/{system,system-generators},share/wayland-sessions} var/spool/mail dev/{pts,shm}
cp -a "$here/../Dist" .
install -m755 "$here/reboot-init" usr/bin/init
install -m755 "$here/reboot-probe" probe
cp "$here/test-session.py" test-session.py
touch nautica-test-disk
cat >poweroff.py <<'PY'
from pathlib import Path
import ctypes, os
assert Path('/nautica-test-disk').exists() and Path('/proc/1/exe').resolve().name in ('bash','systemd')
os.sync()
ctypes.CDLL(None).reboot(0x4321fedc)
PY
for f in systemctl restorecon grub2-editenv useradd usermod chpasswd pwscore sync getent; do cp -L /usr/bin/$f usr/bin/; done
cp -a /usr/lib64/{systemd,security} usr/lib64/
cp -a /usr/lib/systemd/{systemd,systemd-executor} usr/lib/systemd/
cp /usr/lib/systemd/system-generators/systemd-debug-generator usr/lib/systemd/system-generators/
cp /usr/lib/systemd/system/{*.target,*.slice} usr/lib/systemd/system/ 2>/dev/null || test -e usr/lib/systemd/system/multi-user.target
cp -a /usr/share/cracklib usr/share/
cp /etc/login.defs etc/
cp /etc/default/useradd etc/default/
cp -L /etc/pam.d/{chpasswd,system-auth,postlogin} etc/pam.d/
echo 'wheel:x:10:' >>etc/group
printf 'root:!:::::::\ntester:!:::::::\n' >etc/shadow
chmod 600 etc/shadow
printf 'root:!::\ntester:!::\nwheel:!::\n' >etc/gshadow
chmod 600 etc/gshadow
echo 'shadow: files' >>etc/nsswitch.conf
cd etc/systemd/system
ln -sf /usr/lib/systemd/system/graphical.target default.target
cat >display-manager.service <<'EOF'
[Unit]
Description=Test display manager
[Service]
Type=oneshot
ExecStart=/usr/bin/true
EOF
mkdir -p nautica-firstboot.service.d multi-user.target.wants
cat >nautica-firstboot.service.d/serial.conf <<'EOF'
[Service]
TTYPath=/dev/ttyS0
TTYVTDisallocate=no
StandardError=tty
EOF
cat >nautica-probe.service <<'EOF'
[Unit]
Description=Validate the first boot result
After=nautica-firstboot.service
[Service]
Type=oneshot
StandardOutput=tty
StandardError=tty
TTYPath=/dev/ttyS0
ExecStart=/probe
EOF
ln -sf ../nautica-probe.service multi-user.target.wants/
cd ../../../..
# mkfs runs with UID 0 only in a private user namespace.
unshare -Ur mkfs.ext4 -q -F -L NauticaVM -d boot boot.raw 96M
unshare -Ur mkfs.ext4 -q -F -d root root.raw 4G
