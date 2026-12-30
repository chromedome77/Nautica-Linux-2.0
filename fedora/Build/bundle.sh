#!/usr/bin/bash
# Create a portable kit using only the files covered by the distribution manifest.
set -euo pipefail
export PATH=/usr/bin LC_ALL=C
base=$(dirname "$(dirname "$(realpath "$0")")")
cd "$base/Dist"
sha256sum --quiet -c SHA256SUMS
name=Nautica-Fedora-45-Setup
out="$base/$name.tar.gz"
stage=$(mktemp -d)
trap 'rm -r -- "$stage"' EXIT
mkdir "$stage/$name"
while IFS= read -r line; do
    file=${line:66}
    [[ $file != /* && $file != *..* && ! -L $file && -f $file ]] || exit 1
    cp --parents "$file" "$stage/$name"
done <SHA256SUMS
cp SHA256SUMS "$base/Boot-setup.md" "$stage/$name/"
tar --owner=0 --group=0 --numeric-owner --sort=name --mtime=@0 -C "$stage" -czf "$stage/$name.tar.gz" "$name"
mv "$stage/$name.tar.gz" "$out"
cd "$base"
sha256sum "$name.tar.gz" >"$name.tar.gz.sha256"
printf 'Created %s\n' "$out"
