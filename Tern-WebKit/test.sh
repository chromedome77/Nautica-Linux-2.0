#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
client="$(realpath "${1:-Stage/Tern.app}/Contents/Frameworks")"
mkdir -p .build/check/{Linux,Frameworks}
cp "$client/libtern_core.so" .build/check/Frameworks/
swiftc App/Address.swift App/Library.swift Tests/main.swift -o .build/check/Linux/addresses
.build/check/Linux/addresses
python3 -IB Tests/choices.py "$(realpath "${1:-Stage/Tern.app}")"
for check in engine script;do
    cc -Wall -Wextra -Werror -I. "Tests/$check.c" -o ".build/$check" -L"$client" -lpacificweb -Wl,-rpath,"$client" $(pkg-config --cflags --libs glib-2.0)
done
.build/engine
if [[ -n ${WAYLAND_DISPLAY:-} ]];then .build/script; else echo 'Run .build/script in a private Wayland desktop to check JavaScript.';fi
