#!/usr/bin/bash
set -euo pipefail
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export HOME=$root XDG_RUNTIME_DIR=$root XDG_DATA_HOME="$root/data" XDG_CONFIG_HOME="$root/config" XDG_CACHE_HOME="$root/cache" CFFIXED_USER_HOME=$root
exec_test='
set -euo pipefail
[[ "$HOME" = "$XDG_RUNTIME_DIR" ]]
eval "$(printf %s "test-only" | gnome-keyring-daemon --unlock --components=secrets)"
key="$1"
printf %s "sample value" | "$key" add "Test entry"
get(){ "$key" list | python3 -c "import json,sys; r=json.load(sys.stdin); assert len(r)==1 and r[0][\"owned\"] and r[0][\"label\"]==\"Test entry\" and \"sample value\" not in str(r); print(r[0][\"id\"],r[0][\"modified\"])"; }
read -r path version < <(get)
test "$("$key" reveal "$path" "$version")" = "sample value"
! "$key" reveal "$path" 0
! printf x | "$key" add "Test entry"
printf %s updated | "$key" change "$path" "$version"
read -r path version < <(get)
test "$("$key" reveal "$path" "$version")" = updated
printf test | secret-tool store --label=Other service other-app
read -r other modified < <("$key" list | python3 -c "import json,sys; r=next(x for x in json.load(sys.stdin) if not x[\"owned\"]); print(r[\"id\"],r[\"modified\"])")
if printf changed | "$key" change "$other" "$modified"; then exit 1; fi
test "$(secret-tool lookup service other-app)" = test
echo "Disposable keyring passed"
'
dbus-run-session -- bash -c "$exec_test" dummy "${1:-.build/keyring}"
