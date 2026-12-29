#!/bin/bash
# Run with bash on a private Pacific test desktop, after ./build.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${PACIFIC_TEST:-}" = 1 && "$HOME" == /tmp/pacific-pilot-*/home ]] || exit 1
export CFFIXED_USER_HOME="$HOME" CODEX_HOME="$HOME/.codex"
install -Dm755 Tests/fake-codex.py "$HOME/.local/lib/pacific-native/runtime/bin/codex"
install -Dm644 /usr/lib/pacific-native/Pacific.png "$HOME/Documents/Pacific.png"
install -Dm644 README.md "$HOME/Documents/A long project brief with notes and revisions.md"
printf 'Date,Amount\n2026,100\n' > "$HOME/Documents/Report.csv"
exec ./Build/PacificCodex
