
# Shoal's startup is embedded, so even a diskless VM gets the same language.
set -g shoal_version 1.1.0
set -g __shoal_store (path dirname (status fish-path))/shoal-store
set -g __shoal_config "$__fish_config_dir/shortcuts.json"

function shoal-help --description 'Show the Shoal quick reference'
    printf '%s\n' 'Shoal 1.1.0   /   Quick reference' \
        '  let colors = red blue           block-local list, read with $colors[1]' \
        '  go My Projects                  open a folder with spaces' \
        '  go @work/src                    use a saved folder' \
        '  ls (place @work)                pass that path to any command' \
        '  take Notes for today            make a folder and enter it' \
        '  up 2     back     forward       navigate without retyping paths' \
        '  jump docs                       revisit a matching recent folder' \
        '  shortcuts                       reload and show saved commands' \
        '  with-key SERVICE_KEY program    send a key to one program and its children' \
        '  shoal -P                        start a private session' \
        '  Right accepts a suggestion. Tab completes. Ctrl-R searches history.' \
        '  Open Shoal in Applications to edit shortcuts and keys. Type exit to leave.'
end

function place --description 'Print an exact or unambiguous folder path'
    set -l dest (string join ' ' -- $argv)
    if not set -q argv[1]
        printf '%s\n' "$HOME"
        return
    end
    if string match -q '@*' -- "$dest"
        set -l parts (string split -m1 / -- (string sub -s2 -- "$dest"))
        set -l root (command "$__shoal_store" location "$parts[1]")
        or return 1
        set dest "$root"
        if set -q parts[2]
            set dest "$root/$parts[2]"
        end
    end
    if test -d "$dest"
        path normalize -- "$dest"
        return 0
    end
    set -l here .
    string match -q '/*' -- "$dest"; and set here /
    for token in (string split / -- "$dest")
        test -z "$token"; and continue
        if test -d "$here/$token"
            set here "$here/$token"
            continue
        end
        set -l match
        for d in "$here"/*/
            set -l base (path basename -- "$d")
            if test (string lower -- (string sub -l (string length -- "$token") -- "$base")) = (string lower -- "$token")
                set -a match "$d"
            end
        end
        if test (count $match) -gt 1
            echo 'Several folders match. Type a longer prefix or press Tab.' >&2
            printf '  %s\n' (string escape -- $match[1..5]) >&2
            return 1
        else if not set -q match[1]
            echo 'Folder not found. Try jump or take.' >&2
            return 1
        end
        set here "$match[1]"
    end
    path normalize -- "$here"
end

function go --description 'Enter a folder, even when the name contains spaces'
    if test "$argv" = -
        cd -
        return
    end
    set -l dest (place $argv | string collect)
    or return 1
    test -n "$dest"; and cd -- "$dest"
end
function up --description 'Move up one or more levels'
    set -l levels 1
    if set -q argv[1]
        if not string match -rq '^[1-9][0-9]?$' -- "$argv[1]"; or set -q argv[2]
            echo 'Use up with a number from 1 to 99.' >&2
            return 2
        end
        set levels "$argv[1]"
    end
    cd -- (string repeat -n $levels ../)
end
function take --description 'Create a directory and enter it'
    set -l dest (string join ' ' -- $argv)
    test -n "$dest"; or return 2
    command mkdir -p -- "$dest"; and cd -- "$dest"
end
function back
    prevd $argv
end
function forward
    nextd $argv
end
function jump --description 'Find the most recent matching folder'
    if not set -q argv[1]
        dirh
        return
    end
    set -l phrase (string escape --style=regex -- (string join ' ' -- $argv))
    for folder in $dirprev[-1..1] $dirnext[-1..1]
        if test -d "$folder"; and string match -irq -- "$phrase" "$folder"
            cd -- "$folder"
            return
        end
    end
    echo 'No recent folder matches.' >&2
    return 1
end

function with-key
    if not test -x "$__shoal_store"
        echo 'No account keyring in this session.' >&2
        return 1
    end
    command "$__shoal_store" inject $argv
end
function __shoal_sync
    for name in $__shoal_bound
        functions --erase -- "$name"
    end
    set -g __shoal_bound
    set -g __shoal_places
    test -f "$__shoal_config"; or return 0
    set -l rows (command "$__shoal_store" names)
    or return 1
    for row in $rows
        set -l pair (string split \t -- "$row")
        set -l name "$pair[2]"
        if test "$pair[1]" = folder
            set -a __shoal_places "@$name"
        else if type -q -- "$name"
            echo "Shoal kept the existing command $name. Use shortcuts $name instead." >&2
        else
            function $name --inherit-variable name --description 'Shoal shortcut'
                command "$__shoal_store" run "$name" $argv
            end
            set -a __shoal_bound "$name"
        end
    end
end
function shortcuts --description 'Refresh, list or run a saved command'
    if set -q argv[1]
        command "$__shoal_store" run $argv
    else
        __shoal_sync; or return
        if test -f "$__shoal_config"
            command "$__shoal_store" names
        else
            echo 'Open Shoal in Applications to add shortcuts.'
        end
    end
end
__shoal_sync
complete -c go -c place -a '$__shoal_places' -d 'Saved folder'
complete -c shortcuts -f -a '$__shoal_bound'
complete -c jump -f -a '(string escape -- $dirprev $dirnext)'

function fish_should_add_to_history
    not string match -irq -- '^(\s|.*(password|_key|_token|secret|bearer|sk-[a-z0-9]{8}))' "$argv[1]"
end
function fish_title
    printf 'Shoal · %s' (string replace -ar '[[:cntrl:]]' '?' -- (prompt_pwd))
end
function fish_greeting
    printf 'Shoal  %s   ·   shoal-help for examples\n' $shoal_version
end
function fish_prompt
    set -l result $status
    if test "$TERM_PROGRAM" = Pacific-Native
        printf '\e]133;A\a'
    end
    set_color --bold cyan
    printf '%s' (string replace -ar '[[:cntrl:]]' '?' -- (prompt_pwd -d 2))
    set_color normal
    if command -q git
        fish_git_prompt ' (%s)'
    end
    if test $result -ne 0
        set_color brred
        printf ' [%d]' $result
    end
    set_color --bold blue
    printf ' > '
    set_color normal
end
if test "$TERM_PROGRAM" = Pacific-Native
    function __shoal_start --on-event fish_preexec
        printf '\e]133;C;shoal\a'
    end
end
