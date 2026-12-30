#!/bin/bash
set -euo pipefail
cd "${1:-$(dirname "$0")/../Dist}"
sha256sum nautica_setup.sh setup.py nautica-welcome Install.sh install-rpm-build.sh nautica boot.py setup-menu.py app-access.py check-login.sh nautica-firstboot.service start-session nautica.desktop check-apps.py test-installed.py Nautica*.tar.zst 'Support packages/'*.rpm 'Support packages/inter-font.tar.zst' >SHA256SUMS
