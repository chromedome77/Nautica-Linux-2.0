#!/usr/bin/bash
# Desktop-neutral entry point. All privileged actions run in a visible terminal.
set -euo pipefail
export PATH=/usr/bin LC_ALL=C.UTF-8
unset PYTHONPATH LD_LIBRARY_PATH
cd "$(dirname "$(realpath "$0")")"
[[ $EUID != 0 ]] || { echo "Run Nautica Setup as a regular user." >&2; exit 1; }
sha256sum --quiet -c SHA256SUMS || { echo "Keep the complete, original Dist folder together." >&2; exit 1; }
case ${1:-} in
    --help|-h|help)
        printf '%s\n' './nautica_setup.sh       Desktop review or console setup' \
            '  --cli                  Keyboard setup, even on a desktop' \
            '  --repl                 Command shell. Try check, status, help or quit.' \
            '  --specs                Show hardware and prerequisites without changes' \
            '  --now                  Install the system desktop now with visible progress' \
            '  --interactive          Schedule a guided install at next boot' \
            '  --auto                 Schedule unattended install, then secure onboarding'
        exec ./Install.sh help;;
    --cli|--repl|--specs|--interactive|--auto|--now|--terminal|'') exec python3 -IB ./setup.py "$@";;
    *) exec ./Install.sh "$@";;
esac
