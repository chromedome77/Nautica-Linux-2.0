# Nautica OS Native

**Work in progress.** We're building a Swift-first desktop for Arch Linux. We hope to publish updates frequently. Source changes can arrive before packaged releases.

![How applications, Finder, Native, Hybrid and Setup fit together](docs/nautica-os.svg)

[Desktop and package versions](https://github.com/chromedome77/nautica-os) · [Native](https://github.com/chromedome77/nautica-os-native) · [Setup](https://github.com/chromedome77/nautica-os-setup)

## Current source

See the [shared release record](https://github.com/chromedome77/nautica-os/blob/main/nautica.json) for the packaged revision. Open [Pending Work](native/AI.md#pending-work) for audits, patch reviews and unfinished changes.

Native runs Swift desktop tools in an isolated workspace. The host broker handles requests from other applications. Finder supports file and folder selection, filters, previews, drag and paste. Open requests default to read access. A portal cannot restrict an application that already has full account access.

TextEdit keeps formatting tools and editing state per tab. Registered Swift viewers get first choice unless you explicitly select another app. If a Linux viewer is needed, Finder can draft a request for a Swift alternative. Review the request before sending. [Connect Nautica AI](native/AI.md) to Claude, Codex, Ollama, LM Studio or your own compatible endpoint.

Open [Calculator’s study guide](docs/Calculator.md) for the tape, practice problems, plots and math tutor.

## Screenshots and recording

Use Command (the Windows key on a PC keyboard) with Shift. Press **3** for the whole screen, **4** to drag an area or **4 then Space** to choose a window. Add Control to copy instead of saving, then paste with Command V. Escape cancels selection. **5** or **Print Screen** opens the toolbar. New profiles save screenshots to the Desktop. Existing folder choices are preserved.

A Native login can record the screen to a silent MKV on its Desktop with `wf-recorder`. Select **Stop Recording** when finished. A windowed preview cannot record the host screen.

[Structure and goals](docs/Pacific-OS.md) · [Installation and recovery](docs/Native-install.md) · [Desktop guide](native/README.md) · [Component coverage](docs/Native-components.md) · [Update review](native/updates/README.md)

## Try it

For the offline release, extract the ZIP on a bootable Arch system and follow [the offline instructions](installer/Native-offline.txt). Run `bash Install.sh check` before installing. The release includes the compiled desktop, session bindings and a local package set.

To build from a trusted checkout, start in the repository root.

```sh
./system/Prepare-Pacific-Arch.sh plan
./system/Prepare-Pacific-Arch.sh prerequisites
./system/Prepare-Swift.sh
./system/Prepare-Pacific-Arch.sh check
./system/Prepare-Pacific-Arch.sh build
```

Review the [source installation guide](docs/Native-install.md#source-installation) for Swift toolchain choices and the administrator step. The package lands in `Packages/from-source/`. Leave your current desktop and recovery login in place while testing.

After installation, use a regular account.

```sh
./system/Prepare-Pacific-Arch.sh verify-login
/usr/bin/pacific-native-pilot
/usr/bin/pacific-native window
```

The last command needs a running Wayland display. For a machine with no graphical login manager, use `/usr/bin/pacific-native login` at the local TTY.

## Terminal and GNOME

Run `pacific-native terminal` for the Swift terminal and `pacific-native gnome` for a separate GNOME desktop with Firefox, GNOME Terminal and Files. Both use your Linux account. Run `codex` independently in each. See [setup and access](native/README.md#terminal-and-the-gnome-desktop) for CLI installation, private tools, networking and shortcuts.

## Inside the source tree

* [Swift](native/Swift/) contains the shell, apps, renderer and a C bridge to Linux graphics and input APIs.
* [PacificNativeKit](native/Kit/) contains reusable Swift widgets, preferences, geometry and application models. Its metrics and [vector symbols](native/symbols/) are kept in this repository.
* [Native services](native/) use Python for policy checks, local service adapters and session setup. The [application registry](native/Info.plist) lists the built-in Swift views. App exceptions start disabled.
* [Tests](native/tests/) include layout fixtures and service checks. Run `python3 -IB -m unittest discover -s native/tests` for the service suite. The package build also runs the Swift tests.
* [Installer](installer/) and [system tools](system/) prepare Arch packages and the offline ZIP. Neither a Hybrid checkout nor Cocoa, Nix, GTK or Qt is required to build the desktop.

[Report a security issue](SECURITY.md). The [Native checks](.github/workflows/native-checks.yml) look for credentials in the checked-out revision and run portable security tests. Dependabot can monitor the workflow’s GitHub Actions. For Arch dependencies in the [package recipe](native/PKGBUILD), use [Software Update and patch review](native/updates/README.md).

Keep this source and its distribution archives private. Review [the selected icon sources](native/artwork/README.md) and [wallpaper credits](assets/LumenOS.txt) before redistribution.
