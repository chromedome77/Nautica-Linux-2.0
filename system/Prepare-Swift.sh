#!/usr/bin/bash -p
# Build toolchain only. Run as the user who will build the package.
set -euo pipefail
export PATH=/usr/bin LC_ALL=C
umask 077
fail() { printf '%s\n' "$*" >&2; exit 1; }
(( EUID != 0 )) || fail "Run as an ordinary build user."
[[ $(uname -m) == x86_64 && -f /etc/arch-release ]] || fail 'Arch Linux x86_64 required.'
version=6.4.4
name="swift-$version-RELEASE-fedora41"
url="https://download.swift.org/swift-$version-release/fedora41/swift-$version-RELEASE/$name.tar.gz"
pin=88240d339202f0f23b54248e8837786401e221b622e68fb497b93c2c4cd83a07
fingerprint=52BB7E3DE28A71BE22EC05FFEF80A866B47A981F
base="$HOME/.local/share/pacific-swift"
mkdir -p "$base"
tmp=$(mktemp -d "$base/.prepare-XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/gpg"
fetch() {
    curl --disable --proto '=https' --proto-redir '=https' --location --fail --retry 2 --output "$2" "$1"
}
case "$#" in
    0)
        fetch "$url" "$tmp/swift.tar.gz"
        fetch "$url.sig" "$tmp/swift.tar.gz.sig"
        fetch https://www.swift.org/keys/all-keys.asc "$tmp/release-key-swift-6.x.asc"
        src=$tmp ;;
    1)
        src=$(realpath -- "$1") ;;
    *) fail 'Use Prepare-Swift.sh [directory-with-verified-downloads]' ;;
esac
archive="$src/swift.tar.gz"
printf '%s  %s\n' "$pin" "$archive" | sha256sum --check --status - || fail 'Unexpected Swift archive.'
gpg --no-options --batch --homedir "$tmp/gpg" --dearmor --output "$tmp/gpg/keys.gpg" "$src/release-key-swift-6.x.asc"
gpgv --homedir "$tmp/gpg" --keyring "$tmp/gpg/keys.gpg" --status-fd=1 "$archive.sig" "$archive" >"$tmp/result"
grep -qF "[GNUPG:] VALIDSIG $fingerprint " "$tmp/result" || fail 'Release signer mismatch.'
echo "Swift $version archive checksum and signature verified."
if [[ -e $base/toolchain || -L $base/toolchain ]]; then
    echo "Existing toolchain left unchanged. Run Prepare-Pacific-Arch.sh check to test it."
    exit 0
fi
mkdir "$tmp/unpack"
bsdtar -xf "$archive" -C "$tmp/unpack"
test -f "$tmp/unpack/$name/usr/lib/swift_static/linux/libswiftCore.a"
mkdir -p "$base/compat"
for lib in ncurses form panel; do
    wide="/usr/lib/lib$lib"w.so.6
    if [[ -e $wide && ! -e $base/compat/lib$lib.so.6 ]]; then
        ln -s "$wide" "$base/compat/lib$lib.so.6"
    fi
done
LD_LIBRARY_PATH="$base/compat" "$tmp/unpack/$name/usr/bin/swiftc" --version
mv -T --no-clobber "$tmp/unpack/$name" "$base/toolchain"
echo 'Compiler prepared for native/build.sh. The system compiler and library paths are unchanged.'
