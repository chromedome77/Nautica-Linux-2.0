# Pacific-Native from a clean Arch Linux installation

Target an installed, bootable Arch Linux x86_64 machine with systemd-logind, a normal user, a working local TTY, current package signing keys and a driver that works with your kernel and GPU. You need an administrator for package transactions. Keep a working recovery login until you have tested the hardware.

**Start with a minimal system or keep your existing desktop.** Labwc is the Wayland compositor and window manager for Pacific-Native. The login command starts its own instance. A running GNOME, Plasma, Xorg or second Labwc session is unnecessary. Use window mode inside an existing Wayland session. You can keep Pacific-Hybrid as a separate login choice.

## Offline installation

For the published offline release use [Nautica OS Setup](https://github.com/chromedome77/nautica-linux-setup#install-it-step-by-step). Its downloads, commands and checksums differ from the standalone ZIP.

The following steps apply only to a locally built Native ZIP on a compatible Arch Linux x86_64 base. The booted kernel, hardware driver, firmware, a working regular account and the initialized Arch keyring come from the target machine. There is no need for a Swift compiler, Cocoa, Nix, a login manager or a network connection.

1. Check the release SHA-256 against a trusted copy before extracting. The accompanying checksum file detects accidental damage. The Pacific package is locally built. Arch packages carry their detached signatures.
2. Run `bsdtar -xf` followed by the ZIP filename. Enter the extracted `Pacific-Native-<version>` folder.
3. Run `bash Install.sh verify` to check hashes and resolve both package sets without repositories. Run `bash Install.sh check` to review this machine's changes.
4. Run `bash Install.sh install` in a foreground terminal and enter `INSTALL` to approve staging. Review pacman's transaction. Keep the previous session and cancel if package conflicts or removals appear. The smaller `install-minimal` mode omits the optional audio, networking, Bluetooth, UFW and review packages.
5. As the regular user run `/usr/bin/pacific-native-check` and `/usr/bin/pacific-native-pilot`. If using Wayland, open `/usr/bin/pacific-native window` and check it before logging out. Read [first login and recovery](#first-login-and-recovery) below.

See [offline instructions](../installer/Native-offline.txt) and [component coverage](Native-components.md). The ZIP includes the desktop and its dependencies. Optional third-party applications, AI models and graphics drivers are separate. The source build below needs network access for prerequisites unless already cached.

### Rebuilding the archive

Use a tested package from the source build. From the repository root, select the archive for the current recipe.

```sh
package=$(cd native && makepkg --packagelist) &&
python3 -IB installer/native-offline.py "Packages/from-source/${package##*/}" "../${package##*/}.zip"
```

This requires synchronized core and extra package databases, Python, GnuPG, pacman, bsdtar, and the matching package archives and signatures in /var/cache/pacman/pkg. The builder verifies the cached files and aborts on missing dependencies or signature errors. Keep the ZIP and checksum outside the source tree.

## Source installation

Use a trusted checkout and review the scripts and [package recipe](../native/PKGBUILD) before running them. Run these commands from the repository root as your regular user. For a truly minimal install, the administrator needs to install Git and sudo and configure a sudo-capable account first. Install `base-devel` before the first command so `makepkg` can read the recipe.

The [window server build](../native/windowserver/build.sh) reads `$HOME/Desktop/PacificKit/compositor/labwc-0.20.3.tar.gz`. Copy the [pinned source archive](https://github.com/chromedome77/nautica-linux/blob/main/compositor/labwc-0.20.3.tar.gz) there if missing. Keep the archive compressed. The build checks its SHA-256 before applying the patches.

1. Run `./system/Prepare-Pacific-Arch.sh plan` to print dependencies. Run `./system/Prepare-Pacific-Arch.sh prerequisites` to review a full Arch upgrade with the required build and runtime packages. Check pacman's proposed changes. If the kernel or graphics driver changes, follow the normal Arch reboot procedure before testing graphics. Choose your own matching graphics and Vulkan driver. The script makes no driver, bootloader, multilib or display-manager changes.
2. Run `./system/Prepare-Swift.sh` for the pinned Swift 6.4.4 Linux compiler. The download is about 1.1 GB and needs several GB unpacked. The script checks a pinned archive SHA-256 and the [Swift 6 release signing key](https://www.swift.org/install/linux/tarball/), then unpacks into your account. It leaves any existing toolchain alone. For offline setup, pass the directory containing swift.tar.gz, swift.tar.gz.sig and release-key-swift-6.x.asc as its only argument. A full Swift 6 toolchain with FoundationEssentials and static Linux libraries can also be selected with `export SWIFTC=/absolute/path/to/swiftc`. The Hybrid SwiftUI SDK is optional.
3. Run `./system/Prepare-Pacific-Arch.sh check` from a normal host terminal. This checks the package dependencies, source inputs, Inter font, Wayland development files, static Swift linking, session file, Labwc configuration and Bubblewrap namespaces. An outer sandbox can block the namespace check. Resolve the failing check before installing.
4. Run `./system/Prepare-Pacific-Arch.sh build` to build and test without installing anything. Find the archive in Packages/from-source. To install, run `./system/Prepare-Pacific-Arch.sh install`. This rebuilds from source, requests typed confirmation, stages the exact package under /var/cache and uses pacman to install only Pacific-Native. Building does not require downloading any AUR icon packages. The source checkout includes the selected SVGs and the build exports them to textures.
5. Run `./system/Prepare-Pacific-Arch.sh verify-login`. It checks the system package, entry point, runtime libraries, configuration, renderer and namespace support. Run `/usr/bin/pacific-native-pilot` as your regular user to check a private headless frame. Test `/usr/bin/pacific-native window` first if you are already using Wayland. Use the absolute path so an older user-local preview cannot shadow the system launcher.

## First login and recovery

* **Existing display manager** — Save your work after the checks pass. Log out, select **Nautica OS Native** in a manager that reads /usr/share/wayland-sessions and sign in. If your previously installed session is Pacific-Hybrid, it keeps the pacific-shell ID. The Native-only source installer leaves it unchanged.
* **No display manager** — Sign in on a local text console as a regular user. Run `/usr/bin/pacific-native login` from that shell. The session needs the active logind seat and the private runtime directory set by PAM. Exit to return to the console. This is also a way to test before configuring a greeter. Avoid running it as root, over SSH or from a graphical terminal.
* **Graphics fallback** — Try `/usr/bin/pacific-native login --software` from the TTY or `/usr/bin/pacific-native window --software` in Wayland. The flag switches the nested renderer. The outer compositor still needs working display hardware. Test monitor arrangement, input, audio, suspend and recovery on your own hardware. A private window test does not cover a physical seat or a lock screen.
* **Bindings** — [The supplied profile](../native/labwc/rc.xml) installs under /usr/lib/pacific-native/labwc. It includes Alt+Tab, Alt+F4, title-bar controls and Ctrl+Alt+Backspace for emergency compositor exit. Use the normal Pacific menu to log out and save work. The Swift shell handles Ctrl+Space, Ctrl+W and search. No edits to ~/.config/labwc or a global XKB layout are needed.
* **Rollback** — Select the previous session or a TTY. Reinstall your previous trusted package with pacman, or remove only pacific-native after reviewing the transaction. Leave other Linux libraries, user files and session packages intact. The source installer does not enable a greeter or edit boot defaults.

## What stays separate

Keep your existing audio, authentication, networking and other CLI services. On a new system choose an audio service and a network manager as appropriate. The desktop can use NetworkManager with python-dbus, PipeWire with its PulseAudio interface, Bluetooth via BlueZ and UFW if installed. No setup script enables, disables or masks units. Avoid copying the hardware-specific files in system/etc onto another machine.

Activity Monitor is built into Native. Open **System Settings → General → Applications** to choose [optional account exceptions](../native/README.md#applications-and-exceptions). Install the applications separately. Steam and Citrix require xorg-xwayland. Steam may also require the Arch multilib repository and the matching 32-bit graphics libraries. A new system has no approvals. Personal apps, credentials, private settings, bulk data, browser profiles and compiled packages are excluded from the source release.

The [patch reviewer](../native/updates/README.md) is opt-in.
