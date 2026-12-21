# What ships in Pacific-Native 0.3.8

The Native installer contains one Pacific package, `pacific-native`. Its 16 built-in views run in the Swift shell. [Info.plist](../native/Info.plist) lists them. Swift owns the interface and GPU drawing. A small C bridge, Linux libraries, Labwc and Python services are also required. The [installation guide](Native-install.md) explains the two ways to try it.

Cocoa, AppKit, Argon and Nix are unnecessary for this desktop. They remain separate for developers working on Mac app compatibility. The Native package does not load the Hybrid toolkit, GTK or Qt. A Swift application that links GTK still needs a separate compatibility decision.

## Component coverage

| Repository area | Native implementation and limits |
| --- | --- |
| pacificshell | [Swift desktop](../native/Swift/) with menu bar, Dock, search, panels, windows, notifications and Settings. |
| pacificapps | Finder, Pictures, TextEdit, Calculator, Activity Monitor, Pacific AI, Weather, Icon Preview, System Report, About and utilities. Player handles local audio. The Swift Terminal is a read-only workspace console. Isolated Bash opens a temporary Foot terminal. |
| pacifickit | [PacificNativeKit](../native/Kit/) supplies layout, input, preferences, menus, widgets, workspace and application models. |
| pacificpilot, plugins | [Swift Pilot](../native/Pilot.swift) starts a private headless Wayland desktop and checks a rendered frame. The full remote input and agent plugins remain separate. |
| extensions | [Workspace](../native/Kit/Workspace.swift) and the [broker](../native/broker.py) handle file access. No third-party extension loader is included. |
| menus | [Native menus](../native/Swift/Menus.swift) and [context menus](../native/Swift/ContextMenus.swift) use built-in actions. GTK and Firefox menu import is excluded. |
| glass, gpu | [Glass](../native/Swift/Glass.swift) and the [renderer](../native/Swift/Renderer.swift) use OpenGL ES and a [C bridge](../native/Swift/Bridge.c). No CUDA build dependency. |
| shell, compositor | [Arch recipe](../native/PKGBUILD), [session entry](../native/pacific-native-session.desktop) and [Wayland bindings](../native/labwc/rc.xml). Uses the Arch Labwc package. The Hybrid SceneFX patches are separate. |
| login | Existing Wayland login manager or local TTY. No new greeter, automatic sign-in or replacement authentication stack. |
| browser, web, pacificbrowser | The existing Swift Chromium frontend still uses GTK. It is an optional account exception when installed separately. No independent GTK-free browser, embedded PacificWeb engine or legacy browser ships here. |
| care | [Swift Care](../native/Swift/Utilities.swift) checks the session and can reset window layout. Privileged fixes require a separate administrator action. |
| cocoa, sdk | NativeKit ships for Swift development. The [toolchain helper](../system/Prepare-Swift.sh) is for building from source. The Mac compatibility SDK and compiler are outside the runtime ZIP. |
| installer, system | [Offline archive builder](../installer/native-offline.py), [foreground installer](../installer/native-install.in) and [Arch preparation script](../system/Prepare-Pacific-Arch.sh). These are Python and shell tools. |
| tests | [Swift and service tests](../native/tests/), [package verifier](../native/Verify.swift) and Swift Pilot. A headless test cannot establish that a physical GPU, display manager, suspend or recovery works on a specific machine. |

## Account exceptions

In **System Settings → General → Applications**, authorize individual installed applications. Start with all switches off. The five supported exceptions are Steam, Blender, mpv, Pacific Browser and Citrix Desk. The launch prompt explains the access being granted. A separate compositor keeps these windows together. They still run with the normal account's file, device and network access. Use the restricted Compatibility Portal for supported guest tools instead when that access is unnecessary.

Revoking an exception blocks new launches. Quit running applications separately. No login items, default handlers or system daemons are added by these switches. The installer leaves existing CLI tools and services in place.
