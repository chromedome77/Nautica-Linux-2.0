# Pacific-Native

Pacific-Native is a Swift desktop for Arch Linux x86_64. It starts its own Wayland session with Labwc. It can also run in a window while you keep another desktop open.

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

Keep this source and its distribution archives private. Review [the selected icon sources](native/artwork/README.md) and [wallpaper credits](assets/LumenOS.txt) before redistribution.
