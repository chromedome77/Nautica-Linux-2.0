#!/bin/bash
set -euo pipefail
[[ $(realpath -- "$1") =~ ^/tmp/pacific-(native-)?pilot-[a-zA-Z0-9_-]+/home$ ]]
cd "$1"
mkdir -p ICAClient/linuxx64/util .local/bin Downloads
cat > ICAClient/linuxx64/util/storebrowse <<'STUB'
#!/bin/sh
set -eu
case "$1" in
-l) if [ -e "$HOME/store" ]; then cat "$HOME/store"; fi ;;
-a) case "$2" in
https://bad.example.com) exit 150;;
https://wait.example.com) sleep 4;;
*) echo "'$2/Citrix/Store/discovery' 'Example Store'" > "$HOME/store"; cat "$HOME/store";;
esac ;;
-E) printf "'Lab.Desktop' 'Cloud Desktop' 'Desktops'\n'Lab.Write 1'\t'Writer'\t'Office'\n'Finance.Calc' 'Calculator' 'Finance'\n'Browser' 'Browser' ''\n'Editor' 'Editor' 'Tools'\n";;
-L) printf "%s\n%s\n" "$2" "$3" > "$HOME/launched";;
*) exit 5;;
esac
STUB
printf '#!/bin/sh\necho "$1" > "$HOME/file-opened"\n' > ICAClient/linuxx64/wfica
printf '#!/bin/sh\n[ "$#" = 0 ] || exit 1\ntouch "$HOME/workspace-started"\n' > .local/bin/citrix-workspace
chmod +x ICAClient/linuxx64/util/storebrowse ICAClient/linuxx64/wfica .local/bin/citrix-workspace
touch "Downloads/Sample Session.ica"
