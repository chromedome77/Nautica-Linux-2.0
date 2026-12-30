#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p root
cd root
mkdir -p usr/{lib64,bin,lib/{sysimage/rpm,locale},share} etc dev proc sys var/{tmp,lib} tmp run home/tester root opt
for dir in bin lib lib64;do ln -sfn "usr/$dir" "$dir";done
ln -sfn usr/bin sbin
ln -sfn bin usr/sbin
for f in bash sh python3 python3.15 labwc wayland-info dbus-daemon dbus-run-session dbus-launch dbus-broker bwrap tar zstd unzstd grep cat sleep echo dirname basename readlink realpath pwd mount umount mv cp ln mkdir chmod chown install rm rmdir ls sha256sum rpmdb tee lsblk uname find stat id du head tail wc sort touch prlimit setpriv timeout cpio rpm rpmkeys rpm2cpio rpm2archive desktop-file-validate ldd ldconfig grim foot true false env mktemp kill cut ps tr gsettings fc-match gdbus sed awk gawk date file xkbcomp glib-compile-schemas cmp gtk-launch gzip;do
    if [[ -f /usr/bin/$f ]];then cp -L /usr/bin/$f usr/bin/;fi
done
cp -a /usr/lib64/{dri,samba,flexiblas,gio,girepository-1.0,python3.15,gconv,gdk-pixbuf-2.0} usr/lib64/
cp -a /usr/lib/{python3.15,os-release,rpm} usr/lib/
cp -a /usr/lib/locale/C.utf8 usr/lib/locale/
cp -a /usr/share/{X11,xkeyboard-config-2,glib-2.0,mime,applications,wayland,glvnd,drirc.d} usr/share/
mkdir -p usr/share/{fonts,icons,dbus-1/{services,system-services}}
cp -a /usr/share/fonts/{liberation-sans-fonts,liberation-mono-fonts} usr/share/fonts/
cp -a /usr/share/icons/{Adwaita,hicolor} usr/share/icons/
cp -a /etc/flexiblasrc* /etc/{fonts,crypto-policies} etc/
cp -a /usr/share/crypto-policies usr/share/
cp /usr/share/distribution-gpg-keys/fedora/RPM-GPG-KEY-fedora-45-primary fedora-key
cp -a /usr/lib64/ld-linux-x86-64.so.2 usr/lib64/
# Ordinary Fedora runtime files. Leave host users, disks and credentials out.
find /usr/lib64/ -maxdepth 1 \( -type l -o -type f \) -name '*.so*' ! -name 'libQt*' ! -name 'libKF*' ! -name 'libwebkit*' ! -name 'libjavascriptcore*' ! -name 'libclang*' ! -name 'libvulkan_*' ! -name 'librustc*' ! -name 'libopencv*' ! -name 'libnvidia*' -exec cp -a -t usr/lib64/ {} +
ln -sfn ../usr/lib/os-release etc/os-release
printf 'root:x:0:0:root:/root:/bin/bash\ntester:x:1000:1000:Tester:/home/tester:/bin/bash\n' >etc/passwd
printf 'root:x:0:\ntester:x:1000:\n' >etc/group
printf 'passwd: files\ngroup: files\nhosts: files\n' >etc/nsswitch.conf
echo '127.0.0.1 localhost' >etc/hosts
echo 8123456789abcdee0123456789abcdef >etc/machine-id
cp /usr/share/zoneinfo/UTC etc/localtime
chmod 1777 tmp var/tmp
du -sh .
find . -print0 | cpio --quiet -o -0 -H newc -R 0:0 | zstd -q -1 -T6 -f -o ../fedora.zst
ls -lh ../fedora.zst
