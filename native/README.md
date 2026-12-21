# Pacific-Native

This is an opt-in Arch Linux session. [Icon Preview](IconThemes.md) is available from Applications or System Settings → Appearance. Open **Pacific-Native** from the existing desktop to try it in a window. Choose Log Out in the system menu and confirm Exit session to return to the host. The system package also includes a separate display-manager entry. Pacific-Hybrid keeps its existing session identifier `pacific-shell` and startup command. Pacific-Native uses `pacific-native` and its own login command. The two packages install separate entries in /usr/share/wayland-sessions. A user launcher opens a preview and does not register a login choice.

For a clean Arch Linux installation use the [preparation and login guide](../docs/Native-install.md). The session starts its own Labwc compositor. There is no need to edit a personal Labwc configuration or uninstall another desktop.

## What runs

The native process is compiled Swift with a statically linked Swift standard library. Swift owns the views, input handling, glyph cache, texture atlas, shaders and instanced draw submission. A C bridge binds Wayland, EGL, FreeType, libpng, libjpeg-turbo, xkbcommon and seccomp. A Wayland frame callback coalesces changes. The event loop waits for input, resize, a broker reply or a minute change. The GPU path uses OpenGL ES 3 for Swift drawing and Vulkan in Labwc. The software option uses the same Swift renderer through Mesa and Pixman.

Python services handle session setup, the registry and permission checks outside the drawing path. The bundled [Info.plist](Info.plist) declares the application and its built-in views. [registry.py](registry.py) restricts the IDs independently. Each approved native entry selects a built-in view. A new external app needs a reviewed port and manifest change. A Pacific name or icon grants no privileges.

| Class | Behavior |
| --- | --- |
| Pacific-Native | Activity Monitor, Player, Pacific Care, Pacific AI, Icon Preview, Finder, Applications, Pictures, Calculator, TextEdit, Weather, Widget Gallery, System Settings, About, Compatibility Portal and the isolated Terminal are available. |
| Restricted Compatibility | Reviewed, installed system binaries are offered inside the portal. The user must confirm a workspace. |
| System Internal | The broker calls fixed executable paths for Labwc, Bubblewrap, the private bus and Foot. |
| Unclassified | Absent from discovery and rejected by the broker. |

Open Applications from the Dock. Ctrl+Space opens Search, and the command key also works when the host passes it through. Search finds approved Native entries, text documents and simple calculations. Selecting a calculation opens Calculator and copies its value to the Native clipboard. Type a name and press Return to open it. Ctrl+W closes the current view and Escape backs out. The Go menu opens the Compatibility Portal.

## Applications and exceptions

Open **System Settings → General → Applications** or search for **App Exceptions**. Each switch adds one app to Finder, Applications and Spotlight. Use Open to launch it. Revoke access at any time to block new launches. A running application keeps its current access. There is no automatic conversion of SwiftUI, GTK or Qt apps into trusted built-in Swift code.

* Activity Monitor uses a Swift table, sortable process statistics and CPU and memory history. Pause stops sampling. It has no process control operations and skips arguments and environment variables. It reads at most 4,096 processes per sample. CPU percentages for a process can exceed 100 on multiple cores. The original Hybrid app retains its inspector and other tools.
* Terminal opens a Swift console for the private Native workspace. Type help to list its read-only commands. The Isolated Bash button opens a full temporary Bash session in Foot after confirmation.
* Player plays local audio files up to 512 MiB in ~/.local/share/pacific-native/Music. Install ffmpeg and libpulse and provide a running PulseAudio or PipeWire Pulse server. The FFmpeg CLI receives one file descriptor inside a separate offline namespace. Only raw stereo audio goes to the playback client. No audio server socket is mounted in the decoder. Video playback and a media importer remain separate work.
* Pacific Care checks desktop assets, private storage, settings pipes and audio tools. It can restore the default window layout and open Activity Monitor or Software Update. It does not perform privileged repairs. Run pacific-native-check for the Swift package verifier.
* Steam, Blender and mpv are optional Linux apps. Pacific Browser and Citrix Desk are Swift apps with toolkit dependencies. All five start disabled. The isolated Bash session and Compatibility Portal keep the separate offline policy. The new channel is absent from guests. Desktop entries, MIME associations, login items, executable paths supplied by preferences and shell fragments cannot select a host program.
* The exception profile grants **ordinary host account access**, including files, networking, GPU devices, child programs and account services. Use it only for apps you trust. A separate [Labwc session client](https://labwc.github.io/labwc.1.html) gives each instance its own display, runtime directory and D-Bus session without activation. This window does not sandbox the app. An application can find other sockets and start its own helpers. The policy assumes the signed-in account, host-side broker and built-in Swift shell are trusted. It cannot prevent a malicious process already running as the user from changing that user's files. The confirmation ticket prevents accidental replay and expires after 45 seconds.
* The host broker checks paths under /usr and ignores desktop launch commands. Citrix Desk is the only user bundle. The expected location is ~/Applications/Citrix Desk.app. Inspect the bundle before allowing it. Approval records a digest of its code and resources. Each launch uses a matching temporary copy. Revoke and reapprove after reviewing a new build. Citrix Workspace and its helpers are installed separately and can access your account. No credentials, personal bundles, Steam library or browser profile are transferred by this package.
* Grants are stored separately in ~/.config/pacific-native/AppExceptions.plist with owner-only permissions. Remove approvals with the switches. If the file is malformed, close all Native sessions and move it aside for inspection. Subsequent sessions start with no exceptions. No CLI inventory feeds into the graphical allowlist. These controls never stop, remove, enable, mask or reconfigure host services.

## PacificNativeKit

The reusable Swift module in Kit provides logical pixel rectangles, grid layouts, title bar controls, window bounds, typefaces, palette and sizing. Both painting and hit testing use these rectangles. The build translates the current PacificKit palette, selected CSS rules, shell constants and icon artwork into Swift values and textures. Cairo is used only while building the traffic light assets. The package ships the static library, module and source under /usr/lib/pacific-native/Kit. The Swift renderer uses a texture atlas, instanced drawing, a cached GPU wallpaper blur and asynchronous image decoding. Only the render thread touches EGL.

The module also includes a UTF-8 text buffer, a bounded arithmetic parser, private storage, folder navigation and toolbar models, 21 control definitions and scalable reference layouts. The Wayland bridge uses the preferred integer buffer scale on compositor protocol version 6 and later. Swift keeps positions and input in logical points while the renderer scales the EGL buffer and glyphs. Drawing and event handlers live in Swift/. Linking this library does not automatically port a GTK-backed application.

## Using the Native desktop

Open Search with Ctrl+Space. Use Ctrl in the preview when the host intercepts the command key.

| Area | Controls |
| --- | --- |
| Finder | Ctrl+1 through Ctrl+4 switch Icons, List, Columns and Gallery. Ctrl+T adds a tab. Drag tabs to reorder. Ctrl+W closes the tab. Ctrl+[ and Ctrl+] step through its history. Click a path component to go up. |
| Sidebar and content | Drag the sidebar divider. Click a section heading to collapse it. Use + on a Native subfolder to add or remove a favorite. Use Ctrl+G for a folder or unique prefix. Ctrl+F searches text filenames and wallpaper titles. Save a query to reuse it in the sidebar. |
| Appearance | Right-click the Finder toolbar to customize it. Drag items into the bottom row, reorder them or drag them out. Restore Defaults returns to the Hybrid toolbar. Ctrl+J opens View Options. The View menu toggles the resizable preview pane. |
| Files | Right-click to create, duplicate, rename, move, tag or inspect Native items. Ctrl+I opens Get Info. Ctrl+Backspace moves a closed item to Trash. Choose Move to Documents to recover it. Space opens Quick Look for text or a picture in Pictures → Wallpapers. Left and Right change the preview. |
| Dock | Right-click an app to keep, remove or reorder it. Right-click Downloads for Fan, Grid or List. The last entry opens Finder. |
| TextEdit | Ctrl+N creates a window. Ctrl+O opens Documents in Finder. Ctrl+S saves. Ctrl+Shift+S saves a copy. Ctrl+F finds text. Ctrl+Z undoes and Ctrl+Shift+Z redoes. Clipboard operations stay inside Native. |
| Widgets | Search for Widget Gallery. Fit shows the whole sample up to its reference size. 1× and 2× keep fixed logical dimensions. Drag a blank part of the preview to pan and use the wheel to scroll vertically. The measurement is the rendered panel in buffer pixels, excluding shadows and the separate battery indicator. Open Control uses the actual session state. System Settings → Menu Bar manages optional controls. The Control Center menu includes More Controls. |
| Display and power | The brightness and color controls affect the Swift renderer. They emulate warmth and dimming inside this session. Low Power disables Dock magnification. Battery reads capacity and status for the first system battery when present. |
| Weather | Open Weather to select four preset locations, change temperature units, or enable live forecasts. Updates are off by default. Example readings appear only in the gallery. |

### TextEdit and Pacific AI

Switch between **Text**, **Rich** and **HTML** with the format bar. Select a passage before applying bold, italic or underline with Ctrl+B, Ctrl+I or Ctrl+U. Rich mode saves a UTF-8 HTML fragment. Text mode saves an unformatted copy when changing from an HTML file. Source mode exposes the markup. The renderer supports inline emphasis, underline, paragraph breaks and common entities. Unsupported markup stays in source mode. It cannot run scripts or fetch resources. Syntax colors cover basic keywords, strings, numbers, comments and tags in text and source modes.

Select text, open **Writing Tools**, choose an edit, then review what will be sent before pressing **Generate**. The model button cycles through installed choices. Review the suggestion before pressing **Replace**. Undo with Ctrl+Z. Replacements preserve styling on the unchanged prefix and suffix, with one inherited style for the changed span. There is no document-wide background scan.

Launch **Pacific AI** from Applications or Search. Enter sends and Shift+Enter adds a line. Ctrl+V pastes from the Native clipboard, Ctrl+C copies the latest answer and Ctrl+N starts a new chat. The window keeps up to six exchanges. Each follow-up can include up to four earlier exchanges with the same model within a 6,500-byte history budget. Changing models starts new context. Generation speed uses Ollama’s evaluation counters, excluding load time and prompt processing.

The Swift views use a host helper with one local Ollama endpoint, fixed tasks, a 3,500-byte text budget and a 4 KiB request limit including JSON escaping. The helper checks the system Ollama store at session start and verifies the chosen model before sending text. Start a new window session after installing a model. The helper disallows remote model tags, tool calls and redirects. It keeps chat context in memory and the latest reply in a private temporary directory in shared memory. The local Ollama service must be trusted with text you submit. No download runs at login. Patch reviews use a separate counts-only workflow described in the update guide.

### Account privileges

Open **System Settings → Privacy & Security** to see the host role and protection level. Admin follows the Linux wheel group. Standard users can check updates, read reports and use personal settings. Pacific prevents Standard accounts from changing the machine policy, editing system network profiles, applying firewall changes or initiating a privileged software update through its own controls. External programs remain governed by Linux permissions and their own policy.

High requires typed confirmation for an administrator update or a suggested privileged service restart. Medium requires a separate confirmation. Off omits the extra Pacific update prompt. All levels preserve the final package transaction, administrator authentication and explicit consent for every model-suggested restart. The checker has no installer. The machine policy defaults to High. Selecting a level requires the system package, the fixed root-owned helper, an active local authentication agent and fresh administrator authorization. Changes affect the whole machine. No personal plist can grant Admin. Closing authentication cancels the request.

### Settings and Finder

The sidebar exposes the Hybrid categories and VPN & Filters. General links to About, Software Update, Storage, Login Items, Default Apps, Extensions, Date & Time and Language & Region. Search includes those subpages and Firewall. The search field has a 9-point inset on each side. General and related properties use inset separators within groups.

* **Notifications** configures Native notices. Click the preview corners to choose a position. Right-click the clock to see the history and send a test. History holds at most 50 notices for the session. Host D-Bus notifications are separate.
* **Desktop & Dock** has Fan, Grid and List options for Downloads. Fan uses rotated labels and click targets. Finder displays bounded PNG and JPEG previews and opens them in Quick Look. This targets the private Native Downloads directory. Hybrid keeps its own app visibility switch. Guest discovery remains locked out of Native Applications and Spotlight.
* **Screenshots** saves a PNG of the Native surface or front window. The timer waits zero, five or ten seconds. Ctrl+Shift+3, 4 and 5 are shortcuts when the compositor forwards them. No guest, host or hardware cursor is included. Finder opens the saved files. A capture is limited to 11 megapixels.
* **Displays** uses wlr-randr for available modes, refresh rate, scale, rotation and horizontal arrangement. Output changes affect the host compositor. The service tries to restore the prior state after 15 seconds, on Revert or on supervised shutdown. Unplugging a monitor or a process failure can prevent restoration.
* **Sound** uses pactl. The volume slider previews a value until Apply. Changing the default device or mute state takes effect immediately. **Bluetooth** supports power and previously paired devices through BlueZ. **Energy** uses powerprofilesctl if present. Access depends on the host session and device services. Locking and authentication, new Bluetooth pairing, physical pointer speed, keyboard layout, account administration and update installation remain on the host. Software Update shows cached host package data and the latest [scheduled review](updates/README.md) when configured.
* **Accessibility**, **Mouse**, **Keyboard**, **Menu Bar**, **Appearance** and **Language & Region** change the behavior of this Swift session. Login Items is restricted to approved built-in views. Default Apps can choose Quick Look or TextEdit for text files. Extensions controls bundled menu modules.

### PacificPreferences

The Swift module provides a queue-confined cache in Kit/PacificPreferences.swift. Use one instance per app, set defaults and optional process overrides, read with value(_:in:) and write with update(_:xml:_:). The resolver checks overrides, the requested domain, org.pacific.global and registered defaults in that order. A changed callback delivers changed keys. Call reload for external commits. Shell changes are coalesced for 200 ms and flushed on exit. The renderer performs no preference reads from disk during drawing.

The first launch imports Preferences.txt without deleting it. A version 1 envelope contains a values dictionary and optional type hints for integer-valued reals. Each domain is stored as a private binary plist, with XML available through the Swift API. Writes merge against current data under a directory lock, sync a fresh file and rename it atomically. Files over 256 KiB, unsupported versions and unsafe links are rejected. Malformed source files are preserved. The application validates supported values and restricts login IDs during restoration. System Report → Preferences shows active values including defaults and hides paths and per-file metadata. Some domains are reserved for future settings. Credentials and host network profiles stay outside these plists. Weather.txt remains the fixed four-ID input to the separate forecast helper.

### Diagnostics and crash policy

System Report → Software → Diagnostics shows counters for the current session. Host diagnostics use ~/.local/state/pacific-native/events.sqlite3, outside the renderer and guest mounts. The schema stores UTC epoch minutes, fixed event codes and counts. The database keeps 512 buckets and has a 64-page limit at 4096 bytes per page. SQLite may use a transient rollback journal. Repetitions are coalesced and flushed at shutdown. Unusable or oversized preexisting storage stops persistence without clearing it. Only aggregated events are retained. Raw subprocess logs, file names, credentials and request payloads are excluded.

The launcher, broker and renderer set the soft and hard core limits to zero and disable dumpability. [Linux core handling](https://man7.org/linux/man-pages/man5/core.5.html) can bypass the resource limit for piped crashes. A new [execve](https://man7.org/linux/man-pages/man2/execve.2.html) can reset dumpability, so arbitrary guest executables and third-party processes still depend on host policy. No global crash service or kernel setting changes. Guests see a synthetic user record and temporary home. Denied requests get generic responses. The launch broker limits attempts to five per ten seconds.

### Network and Firewall

Use Ctrl+Space to find **Network**, **Wi-Fi**, **VPN & Filters** or **Firewall**. Settings reads the host state on entry. Refresh reloads it. Each service uses a private session pipe and an atomic status file. The Native compositor and compatibility guests receive no host bus or network socket. Only the trusted shell receives the two request pipes. Closing a sheet before the final action discards the draft.

* **Network → Details** shows the active values and the saved profile. The TCP/IP panel supports DHCP, manual addresses and disabling a family. Renew DHCP Lease requests a reconnect and can interrupt the link. DNS takes comma-separated addresses and IPv4 search domains. Hardware includes auto-connect, MTU for wired and wireless profiles and the IPv4 route metric. WINS and 802.1X are informational. Profiles with multiple addresses, advanced address attributes or unsupported methods stay read only.
* **Proxies** accepts a PAC URL or manual HTTP, HTTPS and SOCKS5 endpoints. Manual entries generate a [NetworkManager PAC script](https://networkmanager.dev/docs/api/latest/settings-proxy.html) for apps that support automatic proxy configuration. Other embedded scripts stay read only.
* **Wi-Fi** shows saved profiles and nearby entries from the NetworkManager cache. It supports the radio switch, connecting to saved profiles and joining open or supported WPA personal networks. A new password goes to NetworkManager through D-Bus. The UI does not retrieve saved passwords or accept enterprise credentials.
* **Add Service** saves an Ethernet location, bridge, active-backup bond or VLAN. Attach bridge and bond members on the host. **VPN & Filters** can connect existing profiles, add one-peer IPv4 WireGuard profiles and list NetworkManager proxies. New profiles start with auto-connect off. Use a separate Connect action to activate one. WireGuard keys go to NetworkManager and never appear in status rows or command arguments. This panel does not configure third-party filtering extensions.
* Profile edits require **OK → Apply**. The host adapter verifies the selected profile again and only changes the requested properties through [NetworkManager](https://networkmanager.dev/docs/api/latest/nmcli.html). Reconnect to use the new settings. NetworkManager and its permissions control availability. Without python-dbus or a working manager, the service lists available local interfaces read only.
* **Firewall** reads UFW service and configuration status, defaults, saved rules and listening ports. Choose a service, a custom port list or a listening port. Review the protocols and source networks before requesting authorization. A rule covers ports for any process using them. There is no application identity filtering or stealth mode. Removing advanced rules requires host tools. Changes use the installed Pacific firewall helper through [pkexec](https://polkit.pages.freedesktop.org/polkit/pkexec.1.html) and need a host authorization agent. Status conflicts, incomplete data, missing helpers or another active manager block changes. A reported service state is not a connectivity test.

### Folder colors and symbols

Right-click a folder to toggle one of seven tags or choose **Customize Folder…** for a live preview and 16 symbols. The last tag applied controls the color. Removing that tag restores the previous color. Turn off **Tint folders based on tags** to keep the labels and use the default folder color. This preference and per-item tags and symbols live in Native preferences. They do not edit host file attributes.

### Data and isolation

Native documents, settings and bookmarks live in the owner-only directory ~/.local/share/pacific-native. Only this directory is writable as persistent storage inside the Native session. Preferences/*.plist records overrides to the presentation imported at startup. Native edits never overwrite the original Hybrid documents. TextEdit supports UTF-8 documents up to 256 KiB and up to 16 windows. Saves use a temporary file and an atomic rename. The editor checks previous contents before replacing a previously saved file.

Finder can read detached copies of up to 40 regular .txt files of at most 256 KiB each from Hybrid Documents. Only directory labels are imported from the Hybrid desktop. The wallpaper gallery exposes up to 120 individual JPEG or PNG files from the bundled collection, current selection, Pictures/Wallpapers and system backgrounds. Neither the guest nor its terminal receives the Native workspace or those images.

When enabled, a host Python helper sends the four selected preset coordinates to [Open-Meteo](https://open-meteo.com/en/docs) approximately every 30 minutes. Forecasts are attributed to Open-Meteo under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The helper accepts only four distinct fixed IDs in Weather.txt. It supplies validated numeric fields through a read-only temporary directory without exposing a network socket to the shell. Live results require a working connection. There is no automatic geolocation.

### Remaining differences

The geometry test checks 126 Hybrid allocations and a separate suite checks widget layouts. Fonts, shadows, translucent layers and wallpaper sampling can still differ. The glass shader uses the current compositor’s four-level blur and saturation on cached wallpaper. It does not sample overlapping windows. Gallery values are illustrative, including the obscured third weather location, represented by Brooklyn.

Ctrl+K opens Connect to Server and stores up to four addresses without credentials. Server mounts, cloud sync, optical media, external devices, live sharing, PDF and video previews, bulk rename and cancellable transfers are not available. Get Info describes access inside the Native workspace. It cannot edit host permissions. The Control Center inventory includes controls without service integrations. Voice assistance, backup automation, music recognition and media controls require additional services. Unavailable controls give status or open related settings.

## Launch policy and isolation

The native session starts with a private home and runtime, a single trusted Labwc configuration, no shared D-Bus or X11 connection, and no XDG startup or systemd environment import. The shell never interprets desktop entries, MIME records, URIs, app bundles, desktop shortcuts or user-defined commands. There is no third-party menu, default handler, startup, background service, settings or file-dialog registration path. A seccomp filter denies execve and execveat in the Swift process before graphics initialization. The broker reads an inherited pipe from that process and accepts only exact registered actions. It has no external service address.

Each compatibility request starts a separate Labwc compositor and a fresh [Bubblewrap namespace](https://github.com/containers/bubblewrap/blob/main/README.md). Only that compositor's Wayland socket goes to the guest. The guest gets its own PID, mount, network, IPC, UTS and user namespaces. It gets a read-only system tree, minimal devices, a temporary home and no native GPU nodes. It sees no host home, X11, shared clipboard service, or host bus. A [private D-Bus configuration](https://dbus.freedesktop.org/doc/dbus-daemon.1.html) omits activation directories. The portal applies [Landlock](https://man7.org/linux/man-pages/man7/landlock.7.html) execute rules for the chosen ELF, loader and image helpers. These narrow ordinary child launches. Namespace isolation is the boundary for code running within a guest. The terminal intentionally supports child programs inside its own isolated workspace.

Close the compatibility window with its top-left close control to discard the workspace. **All guest files and settings are temporary.** No home sharing or networking is enabled. Some features like online exchange rates, host disk inspection, thumbnails and plug-ins are unavailable. Glycin can report that its additional nested sandbox is unavailable because the guest cannot create further user namespaces. The outer guest isolation remains active. Unsupported apps remain absent from the portal.

From a foreground terminal in an existing Wayland session use the following commands.

    pacific-native window
    pacific-native window --software
    pacific-native list
    pacific-native run calculator

The last command requires a foreground TTY. It uses the same isolated guest launcher. The TTY check alone cannot authenticate a user. In the native desktop, Terminal opens Foot inside the disposable workspace. Type the application command there directly.

## Scope and recovery

The standalone package provides its own Swift Finder, Settings, menu bar and shell. The older GTK-backed applications, greeter and Cocoa bridge stay separate. The login entry requires a system package and a regular local account.

The Vulkan compositor is experimental upstream. For a parent compositor without DMA-BUF support, use the software command above. For a failed login, return to the previous session using the display manager or a recovery TTY. The profile still lacks a native lock screen, full host power manager, accessibility bridge and multi-monitor desktop. Keep the existing session for daily use until the required features have been ported.

Close the window or select Log Out and confirm Exit session to leave. To remove the user preview, first inspect the user launcher and symlink. Remove only the Pacific-Native desktop entry, its user command link, and the matching user-owned version directory. The system package can be removed independently with pacman -R pacific-native. Keep the other Pacific and Linux packages installed.

## Headless test

Run /usr/bin/pacific-native-pilot as an ordinary user. This Swift smoke test starts Labwc with a private home, software renderer and headless output, opens Native and checks for a nonblank frame with Grim. It does not take input from the live session or store screenshots. This verifies drawing, not the display manager, physical GPU or user interaction.

## Building and testing

Use a full Swift 6 toolchain with the static standard library. The local toolchain in ~/.local/share/pacific-swift/toolchain is detected automatically. Set SWIFTC to select another full compiler. Build dependencies are declared in PKGBUILD with the compiler supplied separately. The icon conversion step uses librsvg and the selected vectors in artwork at build time. The guest icons come from the locally installed application packages. Wallpaper provenance is recorded in ../assets/LumenOS.txt.

From the pacific-native root run the following commands.

    native/build.sh ../Packages/native-build
    python3 -I -m unittest discover -s native/tests
    native/start.py window
    (cd native && PKGDEST="$PWD/../Packages" makepkg -f)

To compile a client with the installed module, use a matching Swift compiler. Pass the archive as an input file so the driver reads its Swift autolink entries.

    kit=/usr/lib/pacific-native/Kit
    swiftc -static-stdlib -I "$kit" native/tests/Geometry.swift "$kit/libPacificNativeKit.a" -o /tmp/test-pacific-layout
    /tmp/test-pacific-layout native/tests/hybrid.tsv

Only run the graphical integration tests on a disposable Wayland desktop. The guest smoke test actually opens every approved guest and checks its nested compositor output with grim. The boundary test requires wayland-info and gdbus. The profile script prints monotonic timestamps in milliseconds and measures input callback through EGL submission. It cannot measure physical input-to-photon latency.

    python3 -I native/tests/boundary.py
    python3 -I native/tests/exception_workspace.py
    python3 -I native/tests/guests.py
    python3 -I native/tests/profile.py

Run python3 native/audit/collect.py from the project root for a local inventory of toolkit dependencies. Review any report before sharing it.
