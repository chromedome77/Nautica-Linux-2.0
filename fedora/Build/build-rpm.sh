#!/bin/bash
set -eo pipefail
source ./env
d="$D/lib/rpm"
export RPM_BUILD_NCPUS=8
rpmbuild --define "_tmppath $PWD/rpm" -ba --nodeps --define "_topdir $PWD/rpm" --define "_buildhost localhost" \
 --define "_fileattrsdir $d/fileattrs" --define "__check_files $d/check-files" \
 --define "__os_install_post %{nil}" --define "__spec_install_post %{nil}" \
 --define "__elf_requires $d/elfdeps --requires --multifile" --define "__elf_provides $d/elfdeps --provides --multifile" \
 --define "_buildshell /usr/bin/bash" fedora/nautica-windowserver.spec >rpm.log 2>&1 || { tail -20 rpm.log; exit 1; }
tail -10 rpm.log
