#!/usr/bin/bash
# Rehearse the real Pacific Login menu without starting a session or touching state.
set -euo pipefail
export PATH=/usr/bin
cd "$(dirname "$(realpath "$0")")"
package='Support packages/pacific-login-0.1.0-2.fc45.x86_64.rpm'
[[ $(rpm -qp --qf '%{NEVRA}' "$package") == pacific-login-0.1.0-2.fc45.x86_64 ]]
rpmkeys --checksig --nosignature "$package" | grep -q 'digests OK'
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
rpm2cpio "$package" | (cd "$work" && cpio --quiet -idm --no-absolute-filenames './usr/libexec/pacific-login/pacific-login')
program="$work/usr/libexec/pacific-login/pacific-login"
export PACIFIC_LOGIN_SESSIONS="$work/sessions"
mkdir "$PACIFIC_LOGIN_SESSIONS"
entry() {
    printf '[Desktop Entry]\nName=%s\nTryExec=/usr/bin/true\nExec=/usr/bin/true\n' "$2" > "$PACIFIC_LOGIN_SESSIONS/$1.desktop"
}
entry gnome GNOME
entry pacific-native-software Recovery
entry pacific-native Pacific
"$program" --check | grep -Fxq 'desktops: Pacific, Recovery, GNOME'
entry nautica 'Nautica Linux 2.0'
"$program" --check | grep -Fxq 'desktops: Nautica Desktop, Pacific, Recovery, GNOME'
echo 'Pacific Login verified. Nautica Desktop is first when installed.'
