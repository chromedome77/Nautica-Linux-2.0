# Apps

[← Nautica Linux 2.0](../README.md) · [Build instructions](../BUILDING.md) · [Credits](../NOTICES.md)

Choose an app to open its source. For a quick start, [play Letterpress Lane](../README.md#play-letterpress-lane) offline on Nautica OS without compiling anything.

[Files](#files-and-utilities) · [Internet](#internet-and-communication) · [Development](#development-and-system-tools) · [Games](#games-and-experiments) · [Built-in apps](#built-in-apps) · [System stacks](../README.md#system-stacks)

## Files and utilities

[Archive](../utilities/Archive/) · [Disk Map](../disk-map/) · [Legacy App Removal](../utilities/Review/) · [Pacific Installer](../desktop-apps/Installer/) · [Passwords and Keys Swift](../utilities/Passwords/) · [Plist Explorer](../desktop-apps/PlistExplorer/) · [Roller](../desktop-apps/Roller/) · [Shoal](../shoal/)

[![Roller showing the contents of Field Notes.zip with individual file selection controls](../docs/showcase/roller.png)](../desktop-apps/Roller/)

*In Roller, select one file and click **Extract Selected** to unpack just that file.*

[Roller and Pacific Installer](../desktop-apps/README.md) share a Rust archive reader for file extraction and package review.

## Internet and communication

[ChatGPT Swift](../chatgpt-swift/) · [Citrix Desk](../Citrix%20Desk/) · [Claude Swift](../utilities/Claude/) · [Mara](../Mara/) · [Pacific Browser](../browser/) · [Tern WebKit](../Tern-WebKit/) · [Earlier Chromium version](../Tern/)

[Tern 2.1](../Tern-WebKit/README.md) adds private startup, a Windows 11 option for individual tabs and a [developer FAQ with extension examples](../Tern-WebKit/Resources/Extensions/Developer%20FAQ.md).

## Development and system tools

[Hydra Headless](../hydra/) runs Terminal jobs on a private test desktop and checks Sony RAW thumbnails, full-resolution edits and 16-bit TIFF exports in Preview.

[Adaptive Engine](../adaptive/) · [GitHub Manager](../github-manager/) · [Nautica VM Manager](../vm-manager/) · [Open Native](../Open%20Native/) · [Package Monitor](../package-monitor/) · [Pacific Codex](../Pacific%20Codex/) · [Pacific Film](../Pacific%20Film/) · [PacificBench](../benchmark/) · [Tidefetch](../Tidefetch/)

Manage a guest in [VM Manager from Nautica Terminal](../vm-manager/README.md#from-nautica-terminal) or its Swift window. Both show the same power state.

[Shoal](../shoal/README.md) uses the same Rust shortcuts in the Swift window and interactive shell.

[Package Monitor](../package-monitor/README.md#signing-a-reviewed-repack) can sign a reviewed local build and verify it with `nautica-repack`.

**Highly Experimental** · [Nautica Network](../nautica-network/README.md) reopens a saved Ethernet profile in a Rust lab. [Boot an offline VM](../nautica-network/README.md#start-before-login) to check Pacific Login, encrypted DNS, HTTPS and recovery. A separate guest exercises WPA3-only Wi-Fi.

## Games and experiments

<p align="center">
  <a href="../Letterpress%20Lane/"><img src="../Letterpress%20Lane/Letterpress%20Lane.app/Contents/Resources/Rowan.png" width="96" alt="Rowan, the white and teal android with a yellow antenna"></a>
</p>

[Cassette](../disc-deck/Cassette/) · [Disc Deck](../disc-deck/) · [Letterpress Lane](../Letterpress%20Lane/) · [Pawprint](../Pawprint/) · [Stereo Stack](../disc-deck/StereoStack/) (1.1.1, faster software rendering) · [Tidepool](../tidepool/)

## Built-in apps

[Terminal source and tests](../native/README.md) are maintained here against the Native 226.1 host.

These apps ship with the [Native desktop](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4). Open their Swift source on the `native-0.4` branch.

- [Player](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/Swift/Apps/Player.swift) plays music and video with stereo or 3D headphone audio.
- [Finder](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4/native/Swift/Files/Finder) browses files and folders.
- [Calculator](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4/native/Swift/Apps/Calculator) plots equations in two and three dimensions.
- [UI Fix](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4/native/Swift/Apps/UIFix) compares before and after captures in **Applications → Dev Utils**. Select a region and ask Codex for a layout sketch, difficulty and time estimate.

<p>
  <img width="48%" src="../docs/showcase/ui-fix-area.png" alt="UI Fix with Select Area and Open Image beside the design chat"/>
  <img width="48%" src="../docs/showcase/ui-fix-compare.png" alt="UI Fix comparing the 15-second and two-minute Network graphs with a draggable divider"/>
</p>

*Choose a region in UI Fix. Capture the result and slide the divider to check the change.*

[Build the desktop](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/docs/Native-install.md#source-installation) · [Back to Apps](#apps)
