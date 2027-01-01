# Shoal 1.1.0 · build 2

The Swift settings window and the Rust shell share one Rust shortcut and keyring helper. Saved names, locations, aliases and keyring entries keep their existing formats.
Start with `shoal`, read `shoal-help`, return with `exit`. This is an optional interactive shell built from the fish 4.10.0 source, with its own history, config and startup. Bash, /bin/sh, the login shell and scripts keep their existing interpreters. Fish syntax still applies, including `and`, `or`, lists and command substitutions.

```fish
let colors = sea sky
echo $colors[2]
take Project Notes
up
go proj
back
jump notes
```

Tab completes, Right accepts the suggestion and Ctrl-R searches. Exact names win. Ambiguous prefixes stop and show matches. A saved folder named work supports `go @work/src` and `ls (place @work)`. Use quotes for wildcard characters. Use `shoal -P` for a private session. The history filter is heuristic. Never paste a credential into a command or shortcut.

Open Shoal in Applications. Choose an app bundle, executable or folder, or enter an alias such as `ls -lt`. An alias runs a program with arguments and accepts quoted words. Pipelines and substitutions belong in a shell function. Run `shortcuts` after changing settings. Existing commands have priority, so `shortcuts name` explicitly calls a saved name. Settings live under ~/.config/shoal by default.

API Keys uses the desktop Secret Service. Use the masked field, then run `with-key SERVICE_KEY program` with a trusted executable. Its process tree can read, log or transmit that value. The parent shell does not export the variable. A locked or absent keyring must be unlocked or configured in the desktop. There is no file fallback. The QEMU recovery guest has no host keyring or personal shortcuts.

## Build from retained sources

Keep the two archives named in Core/SHA256SUMS. The first is the fish 4.10.0 release tarball from fish-shell/fish-shell. The second contains its pinned Cargo vendor tree including git dependencies and licensing files. Core/engine.patch contains the local changes. Upstream COPYING ships with the app. Retain the complete corresponding sources with every distributed build.

Use an Arch development host with Rust 2024, Cargo with the locked helper crates available offline, libsecret, pkgconf, patch, GNU tar, zstd, Python 3.14, librsvg, gettext, the Pacific Swift SDK and converter, dbus and gnome-keyring. The host provides these tools and system libraries. Run from the app collection root using an empty output directory.

```sh
~/Projects/NauticaOS/Desktop/tools/nautica.py --candidate Desktop
./shoal/build "$HOME/Builds/Shoal-2" --stage
```

The build verifies source hashes, uses a new Cargo home with networking disabled, builds the CLI and app, runs PTY and disposable keyring tests and archives the pair. For private staging use `--stage` as the second argument, then run `./shoal/archive /path/to/Shoal.app` after testing. Set SHOAL_SOURCES to the retained input directory when building from a restored Source folder, for example `export SHOAL_SOURCES="$PWD/inputs"`. The default input location is ~/Projects/NauticaOS/Sources/Shoal-1.0.0. To test the interface run `python3 -IB shoal/Tests/interface.py /path/to/Shoal.app` in a Pacific test environment.

## Local packages

For other Pacific builds or conversions, prepare a reviewed folder with source, recipes, third-party notices and pinned inputs only. Run `tools/app-vault save /path/to/Name.app --source /path/to/clean-source`. The tool rejects links and some sensitive filenames. Review the contents yourself before archiving. It round-trips both archives, rejects conflicting versions, and stores them in separate folders under Packages/Apps and Sources in the local NauticaOS workspace. A changed build needs a new build number. It never uploads a file or prunes Git.

For local, disk, USB or trusted server copies, take the digest from an independently trusted record. Run `tools/app-vault restore bundle.tar.zst --digest "$trusted_digest" /path/to/new-folder`. A mismatched copy is refused before extraction. Use `pacific build /path/to/new-folder/Shoal.app --json` and then `pacific install /path/to/new-folder/Shoal.app`. For a new command, symlink ~/Applications/Shoal.app/Contents/Helpers/shoal to ~/.local/bin/shoal if the name is unused. Keep the source copy and its checksum separately from the install media.
