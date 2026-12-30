#!/usr/bin/bash
# Combine this source revision with the matching private runtime in a fresh directory.
set -euo pipefail
export PATH=/usr/bin LC_ALL=C
here=$(dirname "$(dirname "$(realpath "$0")")")
if [[ $# != 2 || $EUID == 0 ]]; then
    echo "Run ./Build/assemble.sh /path/to/private/Dist /path/to/new-directory as a regular user." >&2
    exit 2
fi
input=$(realpath -e "$1")
output=$(realpath -m "$2")
[[ -d "$input" && ! -e "$output" && ! -L "$output" ]] || {
    echo "Use a private kit directory and an unused output path." >&2
    exit 1
}
work=$(mktemp -d -- "$(dirname "$output")/.nautica-kit.XXXXXXXX")
trap 'rm -r -- "$work"' EXIT
cd "$here/Dist"
while IFS= read -r line; do
    file=${line:66}
    [[ $file != /* && $file != *..* && -n $file ]] || exit 1
    case "$file" in
        'Support packages/'*|nautica-welcome|Nautica-*.tar.zst) path="$input/$file";;
        *) path="$here/Dist/$file";;
    esac
    [[ -f "$path" && ! -L "$path" ]] || { echo "Missing input $file" >&2; exit 1; }
    mkdir -p -- "$work/$(dirname "$file")"
    cp -p -- "$path" "$work/$file"
done <SHA256SUMS
cp SHA256SUMS "$here/Boot-setup.md" "$work/"
(cd "$work" && sha256sum --quiet -c SHA256SUMS && ./nautica_setup.sh check)
mv -T --no-clobber "$work" "$output"
[[ ! -d "$work" ]] || exit 1
trap - EXIT
printf 'Verified installer ready in %s\n' "$output"
