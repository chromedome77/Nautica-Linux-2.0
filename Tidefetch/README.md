# Tidefetch

A Neofetch-style system summary for Arch Linux and the Pacific desktop.

| Command | Result |
| --- | --- |
| `tidefetch` | Show a color summary in the terminal |
| `tidefetch --theme sunset` | Use Sunset colors for this run. Ocean and Forest are also available |
| `tidefetch --plain` | Print just the report, ready to paste into a support request |
| `tidefetch --gui` | Open the desktop window |

Open **Tidefetch.app** in Finder or run `pacific run .` in this project. The terminal command in `~/.local/bin` links to `Tidefetch.app/Contents/Resources/tidefetch`.

The window updates uptime, memory, and root disk usage every five seconds. **Refresh** (⌘R) reads everything again. **Copy** (⇧⌘C) puts the current text on the clipboard, including the local username and hostname. The palette menu saves your preferred window colors.

The CPU count in parentheses is the number of logical processors. Memory usage is total minus available memory. Disk usage is allocated space divided by total capacity on `/`. Both use binary units.

The app reads local Linux system files and uses the installed Fastfetch and pacman programs. Fastfetch runs with its user configuration disabled. GPU and display rows depend on the devices Fastfetch can detect.

## Development

The Pacific toolkit provides `pacific build .`, `pacific test .`, and `pacific preview . --out /tmp/tidefetch-preview`. The terminal command works without importing PacificKit.
