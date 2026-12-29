#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
client="$(realpath "${1:-Stage/Tern.app}/Contents/Frameworks")"
cargo=$(command -v cargo || echo "$HOME/.cargo/bin/cargo")
"$cargo" test --release --manifest-path Core/Cargo.toml --locked
mkdir -p .build/check/{Linux,Frameworks}
cp "$client/libtern_core.so" .build/check/Frameworks/
swiftc App/Address.swift Tests/main.swift -o .build/check/Linux/addresses
.build/check/Linux/addresses
cc -Wall -Wextra -I/usr/lib/pacific-swift/include/web Tests/engine.c -o .build/engine-check \
    -L/usr/lib/cef -Wl,--no-as-needed -lcef -Wl,--as-needed -L"$client" -lpacificweb -Wl,-rpath,/usr/lib/cef:"$client"
.build/engine-check
