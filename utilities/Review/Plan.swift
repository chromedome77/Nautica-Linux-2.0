import Foundation

extension Inventory {
    func script(_ selected: Set<String>) throws -> String {
        let picked = candidates.filter { selected.contains($0.name) }
        guard !picked.isEmpty, picked.count == selected.count,
              picked.allSatisfy({ Audit.overlaps[$0.name] != nil && $0.version.range(of:"^[A-Za-z0-9.+_:-]+$", options:.regularExpression) != nil })
        else { throw Failure("Selection changed. Refresh the audit and choose again.") }
        let ids = picked.map { $0.name+"="+$0.version }.joined(separator:" ")
        return """
        #!/usr/bin/bash
        # Saved review, no automatic changes. Run as yourself. Do not run this file with sudo.
        set -euo pipefail
        export PATH=/usr/bin
        [[ $EUID -ne 0 ]] || exit 1
        check="$HOME/Applications/Legacy App Removal.app/Contents/Helpers/check-plan"
        selected=(\(ids))
        "$check" --check "${selected[@]}"
        if [[ ${1:-} != --remove || $# -ne 1 ]]; then
            echo 'Preview only. Review the list, then pass --remove for interactive removal.'
            exit 0
        fi
        [[ -t 0 && -t 1 ]] || exit 1
        for item in "${selected[@]}"; do
            package="${item%%=*}"
            read -r -p "Type $package to remove it, or press Enter to skip: " answer
            [[ $answer == "$package" ]] || continue
            "$check" --check "$item"
            /usr/bin/sudo -- /usr/bin/pacman -R -- "$package"
        done

        """
    }
}
