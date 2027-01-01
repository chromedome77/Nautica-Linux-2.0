#!/bin/bash
set -euo pipefail
umask 077
ulimit -c 0
out=$(realpath -m "${1:-.build}")
cd "$(dirname "$0")"
export PATH="$HOME/.cargo/bin:$PATH"
mkdir -p "$out"
if [[ -e "$out/Citrix Desk.app" ]]; then echo "Choose a fresh output directory." >&2; exit 1; fi
work=$(mktemp -d "$out/compile.XXXXXX")
trap 'rm -rf "$work"' EXIT
rustc --edition 2024 --test Core/catalog.rs -o "$work/catalog-tests"
"$work/catalog-tests"
rustc --edition 2024 -O -C panic=abort --crate-type staticlib Core/catalog.rs -o "$work/libcatalog.a"
c++ -std=c++20 -O2 -Wall -Wextra -Werror -D_FORTIFY_SOURCE=3 -fstack-protector-strong -c Core/runner.cpp -o "$work/runner.o"
common=(-import-objc-header Core/Desk.h Client.swift Model.swift "$work/runner.o" "$work/libcatalog.a" -lstdc++)
# Pacific's converter only accepts Swift and C targets. Use the same compiler, runtime and launcher with our native objects.
python3 -IB - "$work" "${common[@]}" <<'PY'
import shutil, subprocess, sys
from pathlib import Path
sys.path.insert(0, "/usr/lib/pacific-shell")
from pacifickit.swiftapps import Kit, INSIDE, STARTER, carry

kit = Kit().need()
work = Path(sys.argv[1])
tests = kit.compile(*sys.argv[2:], "Tests/ClientTests.swift", "-o", work/"ClientTests", optimise=False)
if tests.returncode:
    sys.exit(tests.stderr)
subprocess.run([work/"ClientTests"], check=True, timeout=30)
bundle = work/"Citrix Desk.app/Contents"
for sub in ("Linux", "MacOS", "Resources"):
    (bundle/sub).mkdir(parents=True)
result = kit.compile(*sys.argv[2:], "Desk.swift", "-module-name", "CitrixDesk",
                     "-o", bundle/"Linux/Citrix Desk", runtime=INSIDE)
if result.returncode:
    sys.exit(result.stderr)
launcher = bundle/"MacOS/Citrix Desk"
launcher.write_text(STARTER)
launcher.chmod(0o755)
shutil.copyfile("Info.plist", bundle/"Info.plist")
for asset in ("AppIcon.appiconset/AppIcon.png", "Coast.imageset/Coast.png"):
    shutil.copy(Path("Assets")/asset, bundle/"Resources")
carry(kit.runtime(), bundle/"Frameworks")
PY
strip --strip-debug "$work/Citrix Desk.app/Contents/Linux/Citrix Desk"
pacific build "$work/Citrix Desk.app" --json
mv -T "$work/Citrix Desk.app" "$out/Citrix Desk.app"
printf 'Verified %s\n' "$out/Citrix Desk.app"
