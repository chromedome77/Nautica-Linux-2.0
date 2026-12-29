#!/bin/bash
# Exercise pacman's final prompt in a disposable root. Refuse to use the host database.
set -euo pipefail
umask 077
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
root="$work/root"
db="$root/var/lib/pacman"
mkdir -p "$db/local" "$root/usr/share" "$root/etc/pacman.d/hooks" "$root/var/log"
printf '%s\n' 9 > "$db/local/ALPM_DB_VERSION"
for name in removal-example untouched-example;do
  folder="$db/local/$name-1-1"
  mkdir "$folder"
  printf '%%NAME%%\n%s\n\n%%VERSION%%\n1-1\n\n%%REASON%%\n1\n\n%%ARCH%%\nany\n\n' "$name" > "$folder/desc"
  printf '%%FILES%%\nusr/share/%s\n\n' "$name" > "$folder/files"
  touch "$root/usr/share/$name"
done
printf '[options]\nArchitecture = auto\n' > "$work/config"
args=(/usr/bin/pacman --config "$work/config" --root "$root" --dbpath "$db" --logfile "$work/log" --hookdir "$root/etc/pacman.d/hooks")
[[ "$("${args[@]}" -Qdtq -- removal-example)" == removal-example ]]
[[ "$("${args[@]}" --print --remove --print-format '%n %v' -- removal-example)" == 'removal-example 1-1' ]]
fakeroot "${args[@]}" --remove -- removal-example <<< n || true
test -f "$root/usr/share/removal-example"
fakeroot "${args[@]}" --remove -- removal-example <<< y
test ! -e "$root/usr/share/removal-example"
test -f "$root/usr/share/untouched-example"
[[ "$("${args[@]}" -Qq)" == untouched-example ]]
echo "Disposable removal, decline and sibling preservation passed"
