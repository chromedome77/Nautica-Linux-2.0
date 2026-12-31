# Nautica OS architecture and plans

[Current architecture](nautica-os.svg) · [Native package version](../native/PKGBUILD) · [Native commits](https://github.com/chromedome77/Nautica-Linux-2.0/commits/native-0.4/)

This design snapshot covers Native 0.4.0-31.3 on December 26, 2026. The FreeBSD installer and roadmap describe proposals at that point.

## 1. Native on Arch Linux

![How the Native desktop, external apps, compositor and host services work together on Arch Linux](arch-session.svg)

The Swift login screen starts the session through greetd. Native draws into its own labwc instance. The patched session compositor places that surface alongside external windows. The broker checks requests and returns status files. For system changes, `pacific-update` and `pacific-admin` handle approval, and `pacific-sentinel` restores the last working versions.

| Part | Source |
| --- | --- |
| Desktop, services, patch of the window server | this repository, branch `native-0.4` |
| Shared Swift controls, geometry and models | `native/Kit` |
| Login screen, earlier desktop (Hybrid), test tools, list of changes | [Desktop (private)](https://github.com/chromedome77/nautica-linux) |
| Parts that replace NetworkManager and BlueZ | [Native bridges branch (private)](https://github.com/chromedome77/nautica-linux-native/tree/bridges) |
| FreeBSD | [Desktop FreeBSD branch (private)](https://github.com/chromedome77/nautica-linux/tree/pacific-freebsd) |

## 2. Proposed FreeBSD port

The proposed distribution boots from a USB stick and installs the same Swift desktop as the Linux version. FreeBSD services would handle requests through the shared interface. The graphics stack with drm-kmod and seatd had only been tried in a virtual machine.

![Shared Swift code and service implementations for Arch Linux and FreeBSD](platforms.svg)

### The installer

The proposed installer asks for confirmation before writing to disk. Choosing Revise returns to storage planning.

![FreeBSD installation steps from the USB hardware check to first login, with a return to storage planning before any disk changes](installer-flow.svg)

| Question | Choice | Why |
| --- | --- | --- |
| Base system | FreeBSD 15.2 from packages (pkgbase) | The proposal anticipates the removal of older archives in 16.0 |
| Screens | `bsddialog`, own order | FreeBSD's `bsdinstall auto` writes partitions before it has asked everything |
| File system | ZFS | FreeBSD's first choice, and the boot menu can go back to an earlier system |
| Encryption | GELI | the kind that FreeBSD's loader can open |
| Beside another system | only free space, with an EFI partition of its own | the other system's partitions stay as they are. Shrinking them isn't offered |
| If something fails | LightDM and Xfce stay installed | Native hasn't run on a real graphics card there yet |

The team tested the USB image, a windowed Native desktop and the login screen in a virtual machine. At this milestone the installer had yet to run, and hardware testing was pending. Activity Monitor, networking, the firewall, Bluetooth, audio, hardware details and Software Update still needed FreeBSD services. [FreeBSD status (private)](https://github.com/chromedome77/nautica-linux/blob/pacific-freebsd/docs/STATUS.md)

## 3. Goals

The original roadmap aimed to share one desktop across Linux and FreeBSD. These milestones reflect the design snapshot. The [private change notes](https://github.com/chromedome77/nautica-linux/blob/main/CHANGES.md) track later work.

| Stage | Work in progress or in testing | Planned work |
| --- | --- | --- |
| Initial | First real sign-in with 0.4.0-19, FreeBSD installer, comparing everyday interactions with macOS 15 | |
| Next | Network and Bluetooth services, external app isolation, GPU screen recording | A small privileged service called `pacificd` |
| Later | | Native Console, Disk Utility, Keychain Access, Calculator and Video Player. A Vulkan SDK for NVIDIA, AMD and Intel. External app menus in the menu bar. |

The proposed sequence puts `pacificd` before network and Bluetooth services, application isolation before menu integration, and GPU recording before the shared graphics SDK.

See [A pure system](Purity.md) and [Portability (private)](https://github.com/chromedome77/nautica-linux-native/blob/bridges/docs/Portability.md) for the design rationale.

The design calls for isolating external apps, asking for approval before system changes, keeping a recovery path and marking unavailable checks as unknown. Implementations use established cryptographic libraries.
