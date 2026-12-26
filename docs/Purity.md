# A pure system: Native and everything else

Design, 25 December 2026. Part 5 says what exists and what is still to be built.

## 1. The idea

**The system is Native. Everything else is a guest.** A guest can be useful, fast and trusted, but it never becomes a part of the house.

1. **What makes the system is native.** Desktop, Dock, menu bar, Finder, Settings, Spotlight, lock screen, file panels, notifications, and tools such as Disk Utility or Keychain Access are written with Native's own SDK.
2. **Guests are only apps.** Browsers, games, office, development, chat. Never a menu bar item, a Finder add-on, a background service, a theme, a file panel or a replacement for something in rule 1.
3. **A guest has one place.** Applications → Non-Native Apps. The kind of app decides, not a list, so a new one always lands there. It never appears on the desktop, in Utilities or between native apps.
4. **A guest opens without a question and asks when it reaches for more.** Opening is one click. A prompt comes only when the app wants something specific that it wasn't given.
5. **A guest is as fast as a native app.** Protection that costs noticeable speed is the wrong protection.
6. **Removing a guest leaves nothing behind.** All it wrote for itself is in one folder.

## 2. A space for each app

Every guest runs in a **space**: its own memory, its own view of the files, its own connection to the screen.

```
 Native (Swift)  ──  broker: the only door, asks the person
 ───────────────────────────────────────────────────────────
  space: Firefox      space: Claude       space: Steam
  own memory          own memory          own memory
  own files           own files           own files
  graphics card       graphics card       graphics card
 ───────────────────────────────────────────────────────────
  Linux kernel and graphics driver
```

| Wall | How | Cost |
| --- | --- | --- |
| Memory | Each app has address spaces of its own, and can't see that other programs exist (PID namespace). Reading or changing the memory of others is refused (`ptrace`, `process_vm_*`). | none |
| Amount of memory | A control group for each app. If an app uses too much, only that app ends. | none |
| Files | `bwrap`: `/usr` read-only, a home folder of its own, plus what was allowed. | none while running |
| Screen | A Wayland socket of its own: no pictures of the screen, no typing into other apps, no layers over the desktop. | none |
| Session bus | `xdg-dbus-proxy` lets only named services through. | tiny, not for drawing |
| System calls | The filter that Native's extensions have already. | about none |

### Memory for this computer (62 GB)

- Native is guaranteed 4 GB, which guests can't push out (`MemoryMin`).
- All guests together may use everything but 8 GB: **54 GB**. One app alone may use all of it, so a game or a browser is never held short.
- Under pressure guests are slowed first, Native never.

### Graphics

Each space gets the graphics card directly (`/dev/dri`, `/dev/nvidia*`), with the same driver as outside. Vulkan, OpenGL, CUDA and video decoding run at full speed, and pictures go to the screen without being copied. The driver keeps the graphics memory of the apps apart.

### Why not a virtual machine for each app?

It would be the stronger wall, with a kernel of its own, and `/dev/kvm` is here. But NVIDIA's driver can't share the RTX 5080 with a small virtual machine at full speed; the card would have to be handed over whole, and the desktop would lose it. That breaks rule 5. So: spaces for all apps, and later perhaps a virtual machine for a single program that nobody trusts and that needs no graphics.

**What a space can't do:** all spaces share one Linux kernel and one graphics driver. A fault in either could open a way out. That is the price of full speed.

## 3. Permissions

At first an app has: its own folder, the graphics card, sound, and the internet. The rest is asked for when it is needed:

| The app wants | What happens |
| --- | --- |
| One file | It opens Native's file panel. Choosing the file is the permission. |
| A folder, or the whole home folder | Prompt with the folder's name, to read or to change. |
| Camera, microphone, screen | Prompt. While in use, a sign in the menu bar. |
| Saved passwords | Only those the app stored itself. |
| **System files** | Prompt for exactly this change, and the account's password. |

### Changing the system, for example Claude

An app in a space can't change `/usr`, `/etc` or services by itself, and `sudo` does nothing there. In its place there is a command with the same name that hands the request to Native's broker:

> **Claude wants to change the system**
> `pacman -U pacific-native-0.4.0-12.pkg.tar.zst`
> This installs a package and changes files in /usr.
> [ Cancel ]  [ Allow Once… ]

- The broker shows the **real command or files**, never the app's own description of them.
- The password goes to the system's own dialog. The app never sees it.
- Allow counts once. For a folder such as `/etc/nginx`, “Always for this folder” can be chosen. There is no “always for everything”.
- Changed files are copied first, so that Settings can show the change and take it back.
- Settings → Apps → *name* lists what each app may do, each with a switch.

This doesn't break rule 1: the person changes the system, the app only proposes it.

### Moving today's apps in

Signed-in browsers and Claude must not lose their accounts. So their present folders (`~/.mozilla`, `~/.config/Claude` and so on) become part of their space instead of starting empty. First one harmless app, then a browser, then Claude, then Steam.

### The menu bar belongs to the app in front

As on a Mac, the bar shows the menus of the app in front, guests included: its name in bold, its own File, Edit and so on, and Hide, Quit, Minimize and Zoom for all. Native apps have this. For guests it is missing: to the window server, Native with all its windows is a single window, so a click on the bar would bring all of Native in front of the guest.

So the bar (and the Dock) become surfaces of their own above all windows, drawn by the same Swift code. A click on them then moves nothing. The broker reads the guest's menus from the session bus, as Pacific Shell's `appmenus.py` does for Qt, GTK, Firefox and LibreOffice, and passes on only names, shortcuts and numbers. A guest that offers no menus gets the standard ones. This also ends the last fault from before: that a click on the Dock brings all of Native to the front.

## 4. Two SDKs

**Yes, there is an SDK for non-native apps, in fact two.** What is missing is the link to spaces.

| | Native SDK | Guest SDK |
| --- | --- | --- |
| For | parts of the system, apps that we build ourselves | everything else that we build |
| Today | `native/Kit` (PacificNativeKit): sizes, colours, menus, layouts. Buttons, switches and sheets are still spread over `native/Swift`. | PacificKit (Python and GTK) and the Pacific Swift SDK (SwiftUI) |
| Missing | one place for all controls, a gallery, a template | a template with a list of permissions, and a build that installs only into a space |
| Runs | inside Native, in Native's memory | in a space |

Because native apps share Native's memory, **only code that we wrote ourselves may be native**. Code of others is always a guest, also when it is written in Swift.

### One look for all native apps

1. **Controls:** button, switch, field, slider, list, sidebar, toolbar, title bar, sheet, question and menu move into the Kit, once each. Apps no longer draw their own.
2. **Icons:** by name from one table (`native/originals/originals.tsv`). None are drawn by hand.
3. **Gallery:** an app that shows every control and icon in light and dark. What is wrong there is wrong everywhere, and is repaired once.
4. **Template:** `pacific-native new-app NAME` makes a window that has the look from the first second.
5. **Check:** the build stops if an app uses a colour, a size or an icon that isn't from the Kit.

### Where the Mac look comes from

- **Measurements:** pictures of macOS 15 Sequoia in Apple's user guides (support.apple.com) and in the [512 Pixels library](https://512pixels.net/projects/aqua-screenshot-library/macos-15-sequoia/).
- **Artwork:** [WhiteSur](https://github.com/vinceliuice/WhiteSur-icon-theme) (GPL-3.0), unchanged files.
- **Not used:** Apple's own files, such as SF Symbols and the pictures of its apps. Apple allows them only for its own platforms, and Pacific is published on GitHub.

## 5. What exists, and the order

| | State |
| --- | --- |
| Folder Non-Native Apps, by rule; nothing foreign on the desktop | built, in 0.4.0-12 |
| Opening without a question, the apps' own icons | built, in 0.4.0-12 |
| Walls for extensions (`pax_box.py`) and Windows apps (`windows_service.py`) | exist, are the pattern for spaces |
| Spaces for Linux apps (`spaces.py`): files, passwords, screen, bus, X11 | built. The person chooses between Downloads, My Files and Everything |
| Spaces for Steam, programming tools, assistants, Citrix and Hybrid's apps | **missing: they run with all rights of the account** until they can ask for more while they run |
| Permissions for the microphone, the camera, the internet and services on this computer | missing: sound and internet are open to every app, cameras to browsers and calls |
| Pacific Browser through the system's file panel | missing: it asks Finder directly and gets plain paths, so it needs My Files |

1. **Memory:** a control group for each app and the guarantee for Native. Small, breaks nothing.
2. **Spaces** with files, screen and bus, beginning with one harmless app. Measure speed inside and outside; more than 2% slower counts as a fault.
3. **Permissions:** prompts, the page in Settings, and the broker for system changes. Claude moves in only after this.
4. **Menu bar and Dock above all windows,** with the menus of the guest in front.
5. **Native SDK:** controls into the Kit, gallery, template, check.
6. **Native tools** in place of the guests that break rule 1 today: Console, Disk Utility, Keychain Access. Then Calculator and Video Player.
