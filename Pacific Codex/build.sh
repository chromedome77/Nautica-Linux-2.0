#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Build
printf "%s\n" -parse-as-library -O -o Build/PacificCodex > Build/swift.flags
swiftc Sources/*.swift @Build/swift.flags
