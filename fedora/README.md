# Nautica Desktop for Fedora 45

This directory contains the Fedora 45 x86_64 installer source for Native 0.5.0-171.2. It adds a windowed installation and a separate Wayland login. Use a regular Fedora account. The system installer asks for sudo locally and leaves the current session open.

**Start with a local kit.** The repository keeps compiled packages and machine-specific files private. The files under `Dist` are the installer scripts and the checksum manifest for the tested kit. Choose one of the two paths below.

## Assemble from a matching private kit

From the repository root, run the following commands with a private `Dist` directory or an extracted kit and an unused output directory.

```bash
cd fedora
./Build/assemble.sh /path/to/private/Dist "$HOME/Nautica-Fedora-45"
cd "$HOME/Nautica-Fedora-45"
./nautica_setup.sh --repl
```

The assembler takes the desktop archive, welcome program and support packages from the private kit. It uses this branch's scripts, verifies [every checksum](Dist/SHA256SUMS) and runs the offline check before publishing the output directory. Missing or changed inputs stop assembly.

In the REPL try `check`, `access-status`, `help` and `quit`. Use `menu` for the keyboard interface. When ready, run `./nautica_setup.sh --now` in the assembled directory to install or repair the login session. Run `./nautica_setup.sh install` for the windowed desktop alone. See [installation, recovery and reboot options](Boot-setup.md).

## Rebuild from source

[Build/rebuild.sh](Build/rebuild.sh) uses Git revision [05fd534](https://github.com/chromedome77/Nautica-Linux-2.0/commit/05fd534a4be99a9d93f2c8b4eaa7ae6531abc9b6) from this checkout. The original Arch sources stay separate from the Fedora patches. A full build requires a Fedora 45 development machine with the Swift 6.3.2 toolchain and PacificWidgets SDK at the paths in [Build/env](Build/env) and the build script. The [pinned Fedora package list](Build/fedora-packages.txt) supports a local cache via `NAUTICA_RPMS` or download using DNF5. Use `./install-rpm-build.sh` in a foreground terminal if the system RPM builder is needed.

Provide the original Pacific Login 0.1.0-1 sources, the pinned labwc source archive and the Inter font archive with its license. The build verifies the labwc and font digests. The window server source RPM in `Build/` can also supply labwc when `NAUTICA_LABWC_SOURCE` is unset.

```bash
# Run from fedora/
export PACIFIC_LOGIN_SRC=/path/to/PACIFIC_LOGIN
export NAUTICA_LABWC_SOURCE=/path/to/labwc-0.20.3.tar.gz
export NAUTICA_INTER_FONT=/path/to/inter-font.tar.zst
./Build/rebuild.sh "$HOME/Nautica-rebuild"
cd "$HOME/Nautica-rebuild/Dist"
./nautica_setup.sh check
```

A fresh build produces its own manifest. Keep the output outside Git. Review the repository's asset credits before distribution.

## Optional 2D window movement

After starting an updated session, open **System Settings → Accessibility → Motion** and turn on **Use a tinted preview when moving windows**. Drag a built-in window by its title bar. A blue preview follows the pointer. Let go to show the window at full detail or press Escape to cancel. Reduce transparency and Increase contrast give it a solid fill. The switch starts off and can be changed immediately. External applications and resizing keep their existing behavior.

On Intel Arrow Lake integrated graphics this uses the standard Wayland subsurface protocol. No graphics driver replacement, firmware setting, reserved video memory or kernel parameter is required. To test a Fedora installation on a private GPU display run `python3 -IB native/tests/drag_preview.py /opt/nautica-linux-2.0` from the repository root. The [renderer change](https://github.com/chromedome77/Nautica-Linux-2.0/commit/d4da3a856be8626b3751ce2d4a19aa64e0c8461c) is also available as a [source patch](https://github.com/chromedome77/Nautica-Linux-2.0/commit/d4da3a856be8626b3751ce2d4a19aa64e0c8461c.patch) for the earlier native tree.

## Desktop themes and Ink

Choose **System Settings → Appearance → Themes…**. **Save Current…** stores the current visual settings locally. Select a saved theme and use keys **1–5** to choose which groups change. Press Return to apply. **Previous** returns to the look before the last change. **Tab** switches to the existing Bar Themes library. Old saved bar themes remain available. Login, privacy and accessibility choices stay independent.

In **Appearance**, choose **Ink** under Widget theme for the optional high-contrast widget style. The Terminal guide, cursor and optional moving-window preview use the desktop accent. Select Slate for a gray drag preview. See the [profile guide and verification steps](https://github.com/chromedome77/Nautica-Linux-2.0/blob/fedora-45-nautica-desktop/native/TitleBarThemes.md).

## Terminal and diagnostic research

Start a new session after upgrading. In Terminal, press **F1** at the Bash prompt for the guide. Try `git sta` and **Tab** to show choices, **Shift+Tab** to cycle backward and **Up** to recall a command by its first letters. Suggestions stay local. Review pasted commands before pressing Enter.

If the terminal font lacks a Braille pattern (U+2800–U+28FF), the renderer draws the dots in the cell at the current zoom. Leave btop’s **Graph symbol** on **braille** for full detail. The shell text, ANSI colors and btop configuration stay unchanged. To check the grid in Bash, run `printf '⠁⠂⠄⡀ ⠈⠐⠠⢀ ⣿ █\n'`. Two groups of four dots should descend from left to right, followed by an eight-dot cell and a solid block.

From the repository root, run `python3 -IB native/tests/terminal_graphs.py /opt/nautica-linux-2.0` to check all 256 patterns in regular and bold on a disposable Wayland display. An optional second argument selects a candidate PacificNative executable. The test uses the installed labwc, grim and Pillow.

In Nautica AI, choose public web research with Codex and start a troubleshooting question with **Doctor** to select the official site list. Leave private data out of the question. Suspicious replies are blocked before display, history or export. The alert describes the problem without reproducing the instructions. Verify findings independently. Detection depends in part on the provider and cannot guarantee safety.

## What the installer applies

- Terminal uses JetBrains Mono for regular and bold text. The Fedora build includes both faces and the SIL Open Font License from the signed `jetbrains-mono-fonts` RPM in Nautica's private share. The renderer checks character widths before selecting a font. It can also use Noto Sans Mono or Liberation Mono. Desktop labels keep their existing font. Run `./nautica_setup.sh --now` to repair existing copies, then start a new Nautica session after saving your work. For a windowed installation alone, use `./nautica_setup.sh install` and reopen Nautica.
- [App access](Build/app-access.patch) uses the Fedora account home for Terminal, Codex, Claude and verified Linux launchers. Account access includes the user's files and network. Saved restrictions, safe mode and the account opt-out take precedence. Windows programs keep their existing policy.
- [Runtime repair](Dist/app-access.py) verifies known versions before replacing files and preserves local edits. Protected Nautica brokers reject writable executable memory. Browser engines retain their own runtime protections.
- [Window tracking](Build/window-tracking.patch) adapts the desktop and its private PyWayland 0.4.17 copy so the Dock, overview and app switcher can see open windows.
- [Pacific Login](Build/pacific-login.patch) lists Nautica Desktop first and remembers successful session choices. Setup updates the matching active Pacific Login package only.

## Verification

Read the [test results](Tests/access-result.txt). Run `./nautica_setup.sh verify-system` and `./nautica_setup.sh verify` from a complete kit to check the installed copies. Run `python3 -IB Tests/test-session.py --private` from `fedora/` to check the installed login and actual window tracking on a temporary display.

The pipeline and access suites expect a complete local `Dist` directory. Run `python3 -IB Tests/test-pipeline.py` for the menu, REPL and install guards. On a matching installed system, run `python3 -IB Tests/test-app-access.py` for policy and repair tests. `./Tests/test-access-vm.sh` exercises the desktop in a disposable Fedora guest with Firefox, loopback networking and a synthetic unprivileged account.
