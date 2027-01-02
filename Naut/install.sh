#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
if (( EUID == 0 )); then echo 'Run as your normal account.' >&2; exit 1; fi
if [[ -f /run/nautica-root.desktop ]]; then
    echo 'This system uses a sealed image. Integrate Naut with boot/stage.py before sealing.' >&2
    exit 1
fi
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
python3 -IB build.py "$stage" "$@"
prefix=/nautica/System
lib=$prefix/Library/Naut
bin=$prefix/Applications/Utilities/naut
for path in "$lib" "$bin"; do
    if [[ -e $path || -L $path ]]; then echo "Keep existing $path. Choose an empty installation." >&2; exit 1; fi
done
echo "Install $bin and $lib as root. User links are a separate step."
du -sh "$stage$prefix"
read -r -p 'Type INSTALL to approve: ' answer
[[ $answer == INSTALL ]] || exit 1
sudo /usr/bin/install -d -m755 "$prefix/Applications/Utilities" "$lib"
sudo /usr/bin/install -m644 "$stage$lib"/{catalog.json,repo.conf,compatibility.py,repository.py} "$lib/"
if [[ -d $stage$lib/Packages ]]; then
    sudo /usr/bin/install -d -m755 "$lib/Packages"
    sudo /usr/bin/install -m644 "$stage$lib"/Packages/*.tar.zst "$lib/Packages/"
fi
sudo /usr/bin/install -m755 "$stage$bin" "$bin"
"$bin" links --dry-run
