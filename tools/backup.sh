#!/bin/bash
# Copies active Nautica OS projects to PRIVATE repositories in your GitHub account: a copy outside this computer.
# Work that is in no commit yet goes along, on a branch of its own. The projects themselves are not changed.
# backup.sh [FOLDER=REPOSITORY …]
shopt -s inherit_errexit; here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
projects=("$@")
if [[ $# == 0 ]]; then
    root=${NAUTICA_WORKSPACE:-$HOME/Projects/NauticaOS}
    projects=("$root/Native=nautica-linux-native" "$root/Setup=nautica-linux-setup" "$root/Desktop=nautica-linux")
fi
say() { echo "  $*"; }
conf=${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/gh}; mkdir -p "$conf" 2> /dev/null
[[ -w $conf ]] || { say "This terminal belongs to the Claude app and can't keep a GitHub sign-in."; say "Please double-click “Back Up Pacific” on the desktop. Nothing was uploaded."; exit 1; }
echo; say "Back up Nautica OS to GitHub"; echo
for p in "${projects[@]}"; do say "${p%=*}"; say "    to your private repository “${p##*=}”"; done
echo; say "Before that, everything is searched for passwords, keys and personal details. If there is one, nothing is sent."
say "Only you can see them, and people that you invite. A public repository is refused."
say "This is the copy that is left if the disk of this computer fails."; echo
read -rp "  Press Return to go on, or close this window to cancel. " || exit 1; echo
if ! gh auth status > /dev/null 2>&1; then
    say "GitHub needs to know that it is you. Copy the code that appears, and type it on the page that opens."; echo
    GH_BROWSER="setsid -f sh -c 'exec xdg-open \"\$1\" > /dev/null 2>&1' sh" gh auth login --hostname github.com --git-protocol https --web --skip-ssh-key || exit 1
fi
owner=$(gh api user --jq .login) && [[ -n $owner ]] || { say "GitHub doesn't answer. Nothing was uploaded."; exit 1; }
# Everything in the folder as a commit, made with an index of its own: neither the branch nor the files change.
snapshot() {
    local index tree; index=$(mktemp -u); cp "$(git rev-parse --git-path index)" "$index" || return 1
    GIT_INDEX_FILE=$index git add -A && tree=$(GIT_INDEX_FILE=$index git write-tree) || { rm -f "$index"; return 1; }
    rm -f "$index"
    if [[ $tree == "$(git rev-parse 'HEAD^{tree}')" ]]; then git rev-parse HEAD; else git commit-tree "$tree" -p HEAD -m "Work in progress on $(date +%F)"; fi
}
backup() { # FOLDER REPOSITORY
    local repo=$owner/$2 url branch head all private snapshot_ref
    cd "$1" || return 1; url=https://github.com/$repo.git
    branch=$(git symbolic-ref --short HEAD) || { say "This project is on no branch."; return 1; }
    case "$2" in
        nautica-linux-native) branch=native-0.4 ;;
        nautica-linux|nautica-linux-setup) branch=main ;;
    esac
    # Exactly what was searched is sent, even if someone commits in the meantime.
    head=$(git rev-parse HEAD) && all=$(snapshot) || return 1
    say "Looking for passwords, keys and personal details, in older versions too …"
    python3 -I "$here/tools/private_check.py" "$PWD" "$head" "$all" || { say "Nothing of this project was uploaded."; return 1; }
    if private=$(gh repo view "$repo" --json isPrivate --jq .isPrivate 2> /dev/null); then
        [[ $private == true ]] || { say "$repo is public. Nothing was uploaded."; return 1; }
    else
        say "Cannot verify the private repository $repo. Check access and try again."; return 1
    fi
    push() { git -c credential.helper= -c credential.helper='!gh auth git-credential' push "$@"; }
    push "$url" "$head:refs/heads/$branch" || return 1
    if [[ $all != "$head" ]]; then
        snapshot_ref=work-in-progress/${all:0:12}
        push "$url" "$all:refs/heads/$snapshot_ref" || return 1
        say "Unfinished work is on $snapshot_ref."
    fi
    [[ $(git -c credential.helper= -c credential.helper='!gh auth git-credential' ls-remote "$url" "refs/heads/$branch" | cut -f1) == "$head" ]] || { say "GitHub has something else than this computer."; return 1; }
    say "Safe: https://github.com/$repo, branch $branch"
}
bad=0
for p in "${projects[@]}"; do say "── ${p##*=}"; (backup "${p%=*}" "${p##*=}") || { bad=1; say "NOT backed up: ${p%=*}"; }; echo; done
[[ $bad == 0 ]] && say "Finished. The projects are on GitHub now, exactly as on this computer." || say "Not everything is backed up. You can start this again."
exit $bad
