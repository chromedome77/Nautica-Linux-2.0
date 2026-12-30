#!/usr/bin/bash
# Build only in a disposable copy. Never alter an existing Pacific Login project.
set -euo pipefail
here=$(dirname "$(realpath "$0")")
source_dir=${PACIFIC_LOGIN_SRC:-"$HOME/vibe_coded_projects/PACIFIC_LOGIN"}
dest=${1:-"$here/../Dist/Support packages"}
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$dest"
dest=$(realpath "$dest")
cp -a "$source_dir"/{src,assets,system,tests,build.sh,package.sh,pacific-login.spec} "$tmp/"
cd "$tmp"
git apply --no-index --whitespace=error "$here/pacific-login.patch"
export XDG_CACHE_HOME="$tmp/cache"
./package.sh
package=dist/pacific-login-0.1.0-2.fc45.x86_64.rpm
rpmkeys --checksig --nosignature "$package" | grep -q 'digests OK'
install -m644 "$package" "$dest/"
