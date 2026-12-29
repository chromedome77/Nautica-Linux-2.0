#!/bin/bash
ulimit -c 0
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Build
printf '%s\n' -parse-as-library -I /usr/lib/pacific-swift/modules -I /usr/lib/pacific-swift/include \
  -L /usr/lib/pacific-swift/lib -Xlinker -rpath -Xlinker /usr/lib/pacific-swift/lib -o Build/Flow > Build/test.flags
swiftc Sources/{AppServer,Attachments,Session}.swift Tests/Flow.swift @Build/test.flags
test_home=$(mktemp -d /tmp/pacific-codex-tests.XXXXXXXX)
trap 'rm -rf -- "$test_home"' EXIT
mkdir -p "$test_home/Documents"
install -Dm755 Tests/fake-codex.py "$test_home/.local/lib/pacific-native/runtime/bin/codex"
CFFIXED_USER_HOME="$test_home" HOME="$test_home" TEST_HOME="$test_home" CODEX_HOME="$test_home/.codex" timeout 20 ./Build/Flow
