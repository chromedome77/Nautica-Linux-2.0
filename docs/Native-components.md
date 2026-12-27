# What ships in Pacific-Native 0.4.0

The Native installer contains one Pacific package, `pacific-native`. Its 19 built-in views run in the Swift shell. [Info.plist](../native/Info.plist) lists them. Swift owns the interface and GPU drawing. A small C bridge, Linux libraries, Labwc and Python services are also required. The [installation guide](Native-install.md) explains the two ways to try it.

Cocoa, AppKit, Argon and Nix are unnecessary for this desktop. They remain separate for developers working on Mac app compatibility. The Swift renderer does not load the Hybrid toolkit, GTK or Qt. A Swift application that links GTK still needs a separate compatibility decision.

## Component coverage

| Repository area | Native implementation and limits |
| --- | --- |
| pacificshell | [Swift desktop](../native/Swift/) with menu bar, Dock, search, panels, animated windows, notifications and Settings. |
| pacificapps | Finder, Pictures, TextEdit, Stickies, Calculator, Activity Monitor, Pacific AI, Weather, Icon Studio, System Report, About and utilities. Player handles local audio. The [Swift Terminal](../native/README.md#terminal-and-the-gnome-desktop) supports Bash, Codex and Claude through a private PTY. Isolated Bash opens a temporary offline Foot terminal. |
| Linux desktop | A separate local GNOME Shell window offers Firefox, GNOME Terminal and Files with account access. Its GTK viewer and GNOME apps run outside the Swift process. |
| pacifickit | [PacificNativeKit](../native/Kit/) supplies layout, input, preferences, menus, widgets, workspace and application models. |
| pacificpilot, plugins | [Swift Pilot](../native/Pilot.swift) starts a private headless Wayland desktop and checks a rendered frame. The full remote input and agent plugins remain separate. |
| extensions | [Workspace](../native/Kit/Files/Workspace.swift) and the [broker](../native/broker.py) handle file access. `.pax` extensions run outside the Swift process, each in [a sandbox](../native/host/extensions/pax_box.npax) with checked permissions, and are managed in System Settings. The [guide](../native/Extensions.md) covers use, making one and the limits. |
| menus | [Native menus](../native/Swift/Shell/Menus/Menus.swift) and [context menus](../native/Swift/Shell/Menus/ContextMenus.swift) use built-in actions. GTK and Firefox menu import is excluded. |
| glass, gpu | [Glass](../native/Swift/Drawing/Glass.swift) and the [renderer](../native/Swift/Drawing/Renderer.swift) use OpenGL ES and a [C bridge](../native/Swift/Bridge/Bridge.c). CUDA is optional and only for Preview's colours. |
| shell, compositor | [Arch recipe](../native/PKGBUILD), [session entry](../native/pacific-native-session.desktop) and [Wayland bindings](../native/labwc/rc.xml). Uses the Arch Labwc package. The Hybrid SceneFX patches are separate. |
| login | Existing Wayland login manager or local TTY. No new greeter, automatic sign-in or replacement authentication stack. |
| browser, web, pacificbrowser | The existing Swift Chromium frontend still uses GTK. It is an optional account exception when installed separately. No independent GTK-free browser, embedded PacificWeb engine or legacy browser ships here. |
| imagecapture | [Swift view](../native/Swift/Apps/Camera.swift) and a [host service](../native/host/media/camera_service.nmedia) that reads the card, makes previews offline and copies into Pictures. |
| items, moves, marquee | File work in Finder and on the desktop: [rules](../native/Kit/Files/FileWork.swift) for copies, names, the Trash and Undo, and the [Swift side](../native/Swift/Files/FileWork.swift) for selection, dragging, questions and progress. |
| Sound effects | [Swift side](../native/Swift/Shell/Sounds.swift), [settings](../native/Kit/Controls/Sounds.swift) and a [host service](../native/host/media/sound_service.nmedia) that plays built-in sounds by name. |
| Emoji & Symbols | [Swift view](../native/Swift/Shell/Characters.swift) and [text rules](../native/Kit/Text/Characters.swift). [characters.py](../native/generators/characters.py) makes the list from Unicode data; HarfBuzz and Noto Color Emoji draw it. |
| preview | [Swift view](../native/Swift/Apps/Preview/Preview.swift) and a [host service](../native/host/media/photo_service.nmedia) that lists Pictures by number and develops photos in a [sealed helper](../native/host/media/photo_engine.nmedia), on an NVIDIA card through [photo_gpu](../native/host/media/photo_gpu.nmedia) when it can. |
| care | [Swift Care](../native/Swift/Apps/Utilities.swift) checks the session and can reset window layout. Privileged fixes require a separate administrator action. |
| cocoa, sdk | NativeKit ships for Swift development. The [toolchain helper](../system/Prepare-Swift.sh) is for building from source. The Mac compatibility SDK and compiler are outside the runtime ZIP. |
| installer, system | [Offline archive builder](../installer/native-offline.py), [foreground installer](../installer/native-install.in) and [Arch preparation script](../system/Prepare-Pacific-Arch.sh). These are Python and shell tools. |
| tests | [Swift and service tests](../native/tests/), [package verifier](../native/Verify.swift) and Swift Pilot. A headless test cannot establish that a physical GPU, display manager, suspend or recovery works on a specific machine. |

## Account exceptions

In **System Settings → General → Applications**, authorize individual installed applications. Start with all switches off. The supported exceptions are Steam, Blender, mpv, Pacific Browser, Citrix Desk and the seven [Pacific apps that are not native yet](../native/README.md#applications-and-exceptions). Apps from Pacific-Hybrid's own Applications are [offered as well](../native/host/apps/shared_apps.napp), each after a question of its own. The launch prompt explains the access being granted. A separate compositor keeps these windows together. They still run with the normal account's file, device and network access.

Revoking an exception blocks new launches. Quit running applications separately. No login items, default handlers or system daemons are added by these switches. The installer leaves existing CLI tools and services in place.
