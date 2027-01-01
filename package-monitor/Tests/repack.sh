#!/bin/bash
set -euo pipefail
umask 077
tool=$(realpath "$1")
fixture=$(mktemp -d)
export HOME="$fixture"
cd "$HOME"
export XDG_CONFIG_HOME="$HOME/.config"
conf="$HOME/.config/nautica-package-monitor"
ring="$conf/signing"
mkdir -p "$ring"
trap 'gpgconf --homedir "$ring" --kill gpg-agent || true; rm -rf -- "$fixture"' EXIT
echo 'Example Builder <builder@example.invalid>' > "$conf/repackager"
# Disposable fixture only. Real keys go through GnuPG's interactive passphrase prompt.
gpg --homedir "$ring" --batch --pinentry-mode loopback --passphrase '' --quick-generate-key "$(<"$conf/repackager")" ed25519 sign 1d
"$tool" init
cat > PKGBUILD <<'PKG'
pkgname=example-repack-proof
pkgver=1
pkgrel=1
arch=(any)
license=(MIT)
options=(!debug)
package(){ install -d "$pkgdir/usr/share/example";echo sample > "$pkgdir/usr/share/example/test"; }
PKG
"$tool" build
pkg="$HOME/.local/state/nautica-package-monitor/repacked/example-repack-proof-1-1-any.pkg.tar.zst"
"$tool" verify "$pkg"
refuse(){ if "$tool" "$@" > /dev/null 2>&1;then echo "Unexpected success";exit 1;fi; }
refuse sign "$pkg"
refuse init
ln -s "$pkg" alias.pkg.tar.zst
cp "$pkg.sig" alias.pkg.tar.zst.sig
refuse verify alias.pkg.tar.zst
cp "$pkg" linked.pkg.tar.zst
ln -s "$pkg.sig" linked.pkg.tar.zst.sig
refuse verify linked.pkg.tar.zst
refuse sign linked.pkg.tar.zst
cp "$pkg" changed.pkg.tar.zst
cp "$pkg.sig" changed.pkg.tar.zst.sig
echo x >> changed.pkg.tar.zst
refuse verify changed.pkg.tar.zst
mv "$conf/fingerprint" pin
printf '%040d\n' 1 > "$conf/fingerprint"
refuse verify "$pkg"
mv pin "$conf/fingerprint"
echo 'Other Builder <other@example.invalid>' > "$conf/repackager"
refuse verify "$pkg"
echo "Repack, signature, tamper, identity and wrong-key checks passed"
