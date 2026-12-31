<img src="Icon.svg" width="74" alt="Disk Map, a white D on a deep blue tile">

# Disk Map

Find the test runs behind a full drive. Open a folder to see its largest children, then switch to **Disk images** to see the oldest files anywhere beneath it. Everything stays on this machine.

**Try it on Nautica OS** with Pacific, Rust 2024, Python, librsvg and the [PacificApp SDK](../sdk/PacificApp/). In this folder, with the locked crates in the local Cargo cache, run

```sh
out=$(mktemp -d)
./build "$out"
pacific open "$out/Disk Map.app"
"$out/Disk Map.app/Contents/Helpers/diskmap" --help
```

![Disk Map showing a sample Projects folder with a 266 MiB total and the largest folders first](Screens/folders.png)

*Outside Nautica leaves out NauticaOS and its linked Desktop, Native and Setup sources. Use Projects to include them.*

Choose **Home** to include hidden app data, caches and downloads. Filter the results by name or age. Click **Modified** to switch between oldest and newest. Select a file to see its path and date. Open **Scan details** for category sizes, exclusions and skipped paths. Use the arrow keys and Return to browse, Backspace to go back and ⌘F to search.

![Four sample disk images sorted oldest first, including two raw images](Screens/images.png)

*Disk images with the seven-day filter shows four older files. These examples use generated sample files.*

## The same scan in Terminal

If the helper is linked on PATH as `diskmap`, run

```sh
diskmap --outside
diskmap --images --older 7 --limit 0 ~
diskmap --sort oldest --days 7 ~/Projects
diskmap --json ~/Downloads
```

The Swift window uses the bundled Rust scanner. The CLI shows the largest 20 results by default. JSON includes all rows, byte counts, Unix modification times, excluded paths and up to 64 skipped paths. Totals include all matching rows before display limits.

- Allocated space counts filesystem blocks, including child directory entries. It excludes the containing folder itself. The scan stays on one device and skips link targets. Hard links count once, assigning protected copies first in Outside Nautica. Shared extents may overlap. Space on disk is not a promise of what deleting a folder would free.
- Age uses the newest modification observed under each child. A day means 24 hours. Unreadable locations make the scan incomplete.
- Disk images are filename candidates. Common VM extensions and raw IMG or RAW files of at least 16 MiB qualify. Installers can appear too. A read-only parent can still be needed by newer snapshots. Check VM definitions and backing chains separately. Disk Map has no deletion command.

## Offline rebuild

The [lockfile](Cargo.lock) pins the Rust crates and their checksums. For an isolated rebuild, on a prepared machine run `cargo vendor --locked --offline ../vendor`, then from the parent directory run `tar --zstd -cf Dependencies.tar.zst vendor` and `sha256sum Dependencies.tar.zst > Dependencies.sha256`. Keep those two files beside this folder and the SDK. The build checks the archive before using its contents, runs the [scanner tests](Tests/scan.py), bundles the window and checks the metadata.

Disk Map 1.0.0 · Build 1 · User 0101 + Codex
