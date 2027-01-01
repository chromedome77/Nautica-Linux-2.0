# ![Nautica OS · Native desktop](docs/showcase/nautica.svg)

## Nautica Linux 2.0

> **You're on the active version: Native 0.5.0-208.3.** This is the current Nautica project and replaces the earlier Nautica repositories.

Nautica OS is an experimental Swift desktop for Arch Linux and Wayland. This branch contains the Native session, built-in apps and host services. The [package recipe](native/PKGBUILD) lists the current version and dependencies.

[Build Native](docs/Native-install.md#source-installation) · [System stacks](#system-stacks) · [Built-in apps](native/README.md) · [26 standalone apps](https://github.com/chromedome77/Nautica-Linux-2.0/tree/main) · [Play Letterpress Lane](https://github.com/chromedome77/Nautica-Linux-2.0/tree/main#play-letterpress-lane)

### Investigate a traffic spike

Open **System Settings → Network → Expand**. Pick a point on the graph to see which apps were transferring data near that time. Select an app on the left to inspect its connections.

[![Network settings with link quality and TCP rates beside a live throughput graph and a socket table](docs/showcase/network-health.png)](docs/showcase/network-health.png)

*With Network Analysis open, the overview shows connection health and recent activity. Both views here use offline sample data.*

[![Live Console filtered to TCP with color-coded blocked connections, journal events and browser transfers](docs/showcase/network-console.png)](docs/showcase/network-console.png)

*Use ⌘F to match an app, port or address. Scroll back to pause the list or export the matching rows to Editor.*

### Ask Nautica AI to change something

Type “Turn on dark mode” or “Allow mpv online”. Nautica AI shows a card with the present value, the new one and what it means. Nothing changes until you choose **Approve**, and **Undo** puts it back. Giving an app your files or whole account asks for your password first.

[![Two Nautica AI windows with approval cards, one in the blue Harbor theme and one in the purple Dusk theme](docs/showcase/ai-approval.png)](docs/showcase/ai-approval.png)

*mpv is about to go from offline to internet only. Pick one of six color themes in Settings → Nautica AI.*

### Players you can pick up

[![Disc Deck, a white 3D disc player standing on the desktop. The lid closes, the case turns and its shadow moves](https://raw.githubusercontent.com/chromedome77/Nautica-Linux-2.0/main/docs/tour/player-in-motion.webp)](https://github.com/chromedome77/Nautica-Linux-2.0/tree/main/disc-deck)

*Disc Deck and Cassette are separate apps that stand on this desktop without a window. [See them both](https://github.com/chromedome77/Nautica-Linux-2.0#players-you-can-pick-up)*

### Pick a pointer

Open **Settings → Mouse** and choose Classic, White, Graphite or Blue. The pointer changes at once, and other apps use it the next time they open. Drag something and the hand is a white glove that closes. Every shape is [drawn from its own geometry](native/generators/pointers.py).

Right-click one of your own pictures in **Pictures** and choose **Move to Trash**, or press **⌘⌫**. **⌘Z** brings it back.

### Keep a playlist in Player

Open **Player** from Spotlight. Press **⌘F** to search YouTube Music in your browser. Copy a song’s share link, switch back to Player and press **⌘V** to give it a name. Drag a track to change the order. Player remembers your list when you sign in again.

[![Player with four local tracks and a saved YouTube Music link between them](docs/showcase/player-playlist.png)](docs/showcase/player-playlist.png)

*Select Winter Light to open YouTube Music. Automatic playback moves to the next local file.*

**V** reveals or hides a local video or embedded cover. Press **M** for stereo balance and three bands of EQ, or **T** to try six palettes and edit the colors. The [Player guide](native/Media.md) covers controls, storage and tests.

[![Mixer showing separate channel meters and a small treble boost](docs/showcase/player-mixer.png)](docs/showcase/player-mixer.png)

*Click a value to enter an exact level. Reset EQ returns the three bands to zero and centers the balance.*

[![Player in Ember with a dotted visualizer and four editable colors](docs/showcase/player-themes.png)](docs/showcase/player-themes.png)

*Choose Ember and Dots for an amber to pink display.*

### Native 0.5.0-164.2

Open **Settings → Displays** to try five scales from Larger Text to More Space. To change only the text, go to **Appearance → System Font**. The preview updates as you choose a family, size and weight.

Open **Home** in Finder to browse your account folders. Choose **Projects** in the sidebar or press **⇧⌘G** and enter `~/Projects`. Create folders, copy files and save documents there with [Read & Write access](native/README.md).

Open **Settings → Energy & Lock Screen** to choose your own picture, clock style and inactivity delay. The account menu lists local users. Press **F3** to see your desktops and move a window. Supported built-in apps remember their size, position and workspace for each display.

**Nautica Care** shows local health checks, GPU memory, recent saves and faults. The [repair review](native/updates/README.md#staged-repair-review) requires a manual request. Its tests use simulated providers. Automatic repair installation and rollback are disabled in this build.

The [creator session](docs/Creator-session.md) describes the GPU governor and experimental process isolation. In a disposable Pacific Pilot window, set `NAUTICA_SEPARATE_ACTIVITY=1` and `NAUTICA_SEPARATE_STICKIES=1` to test the isolated app processes. Stickies requires Pilot’s `PACIFIC_TEST=1`. Built-in apps normally share the shell process.

### Native system and media overhaul

Open **Player**, choose a local file and press **Space** to pause or resume. Press **V** on a local video, then drag the timeline while paused to preview a new position. Native starts MP3 playback with a dedicated decoder and can display a video frame while hardware decoding starts. On compatible NVIDIA systems, eligible high-resolution video then stays on the GPU through preview rendering.

The [system services](docs/Modules.md) separate file access, decoding and display. See [where a system file lands](docs/System-files.md) for the build, installation and session paths, and [Player measurements](native/Media.md) for timing and fallback tests. The filesystem migration remains planned.

### Choose your profile picture

Open **System Settings → Users & Accounts → My Account** and select **Choose Picture…**. Pick a still PNG or JPEG, review the round crop and click **Use Picture**. You can change it later or click **Reset** to bring back your initial.

[![Users & Accounts showing a sample account and the round preview of Rowan, the android from Letterpress Lane](docs/showcase/profile-picture.png)](docs/showcase/profile-picture.png)

*The preview uses sample accounts and [Rowan from Letterpress Lane](https://github.com/chromedome77/Nautica-Linux-2.0/tree/main/Letterpress%20Lane). Only the signed-in account can change its picture here.*

The [offline image decoder](native/host/media/profile_picture.nmedia) checks the file contents and limits each image to 16 MiB, 24 megapixels and 8,192 pixels per side. Native saves only a 128 × 128 square of pixels. The original file and metadata stay out of the profile.

## System stacks

Native supplies the desktop controls and [host services](docs/Modules.md). Linux provides the kernel and drivers. The [package recipe](native/PKGBUILD) separates required libraries from optional services, so individual features depend on what the host has installed.

The stack from top to bottom. Each layer builds on the ones below it.

| | Layer | What it does | Made with |
| --- | --- | --- | --- |
| **1** | **Standalone apps** | Open in windows of their own, or stand on the desktop like Disc Deck and Cassette. | Swift, with C++ or Rust where an app needs it |
| **2** | **Desktop and built-in apps** | Draw the Dock, menu bar, Finder, Settings and Player. | [Swift](native/Swift), one shared renderer |
| **3** | **Shared rules** | Decide layout, text, math and file rules. Draws nothing, so tests run it directly. | [PacificNativeKit](native/Kit) |
| **4** | **Host services** | Check each request from the desktop before they touch files, network, sound or devices. | [Python modules in nine layers](docs/Modules.md#the-host-services-nativehost) |
| **5** | **Windows and graphics** | Place Linux apps between the built-in windows and put the result on screen. | [Patched labwc](native/windowserver), Wayland, EGL and OpenGL ES |
| **6** | **System services** | Run connections, sound, power and disks. | NetworkManager, PipeWire, BlueZ, systemd and UDisks2 |
| **7** | **Arch Linux** | Runs the hardware. | Linux kernel and drivers |

### What the host services cover

In the order of their [layers](docs/Modules.md#the-host-services-nativehost), from the desktop down to isolation.

| Service | What you can do | Components |
| --- | --- | --- |
| [Accessibility](native/README.md#keyboard-and-assistive-technology) | Navigate controls by keyboard and optionally expose them to assistive clients. | Native focus controls and an optional AT-SPI bridge. |
| [Graphics and windows](native/windowserver/README.md) | Use built-in Swift windows alongside Linux apps. | Wayland, patched labwc, EGL and OpenGL ES. |
| [Power](native/host/system/power_service.nsys) | Sleep, restart or shut down the machine and select an energy profile. | systemd-logind and power-profiles-daemon. |
| [Storage](native/host/system/storage_service.nsys) | Inspect disks, mount removable drives and check drive health. | Linux block devices, util-linux and UDisks2. |
| [Bluetooth](native/host/system/bluetooth_service.nsys) | Discover, pair and reconnect devices. | BlueZ and the host pairing agent. |
| [Media](native/host/media/media_service.nmedia) | Play music and video or switch to [3D headphone output](native/host/media/spatial_audio.nmedia). | mpg123 and libsoxr for [fast MP3 playback](native/Media.md), FFmpeg for other formats and fallback, NumPy and libmysofa for spatial audio, wf-recorder for screen capture. |
| [Audio](native/host/media/mixer.nmedia) | Pick input and output devices and adjust individual playback streams. | PulseAudio-compatible server, including PipeWire with pipewire-pulse. |
| [Firewall](native/host/network/firewall_service.nnet) | Inspect rules and review changes before applying them. | UFW or firewalld. Zone controls use firewalld. |
| [Network](native/host/network/network_service.nnet) | Manage Wi-Fi, Ethernet, VPN profiles and DNS. Check [link traffic](native/host/network/dashboard.nnet) and [connections by process](native/host/network/traffic_service.nnet). | Linux networking, NetworkManager and D-Bus. Interface details are read-only without NetworkManager. |
| [App isolation](native/host/core/isolation.ncore) | Launch isolated apps and choose files through a [file picker](native/host/files/filepanel_service.nfiles). | Bubblewrap, Linux namespaces, seccomp and desktop portals. |

## Try the built-in apps

- **Player** — Open a song in Music, click **Playlist** to hide the queue and drag the window narrower. Put on headphones, click **Stereo** and choose a room such as **Concert Hall** for 3D surround.
- **Calculator** — [Plot three rings and a sphere](docs/Calculator.md#three-rings-and-a-sphere). Rotate the plot and hide two rings to follow the remaining curve.
- **Finder** — Select the [sample survey](docs/showcase/coastal-survey.csv) and press **Space**. Sort by **Depth (m)**, filter for `Pacific` and press **⌘F** to find `kelp`. [Quick Look controls and limits](native/README.md#quick-look-tables)
- **Pictures** — Select an image and click **Set as Wallpaper**.

### Startup and recovery

The [workstation startup menu and Recovery Desk](boot/startup/workstation.md) are a separate project. Setup 1.3.0 ships Native 0.4.0-40.1 without this menu. Keep a working login and independent recovery media.

### What survives a renderer failure?

The graphical login test typed `nauticaltest` in TextEdit on 116.1, powered off the VM and upgraded the same writable disk to 119.1. It appended `upgrade`, killed the renderer and typed `continued` after the replacement opened the draft. Both edits landed at the saved insertion point without moving the cursor.

An independent accessibility client opened **Find** after the restart. The test then signed out and back in through GDM. This checks one document and a replacement renderer in a virtual machine. Work since the last draft save can still be lost.

### Keyboard and assistive controls

Press **F7** to reach the active window’s controls, **Tab** to move, **Space** to activate and **Escape** to return. [AT-SPI](native/README.md#keyboard-and-assistive-technology) defaults to off. Read-only mode reports controls. A separate action mode lets trusted clients select visible Finder items, change views, press Calculator keys and open Editor Find. That mode also exposes visible filenames and the Calculator display. It cannot approve dialogs.

## Why build another window manager?

Finder, Editor, Calculator and the menu bar share a Swift renderer. A patched labwc compositor places Linux app windows among the built-in tools. I use ChatGPT and Claude to try ideas on private Wayland desktops.

[Find a module](docs/Modules.md) · [Storage and boot USB](docs/Storage.md) · [Keyboard and accessibility](native/README.md#keyboard-and-assistive-technology) · [Measurements](#measured-response) · [Native package recipe](native/PKGBUILD)

I like having one menu bar, a Dock, Finder and a consistent set of controls across my tools. [GNOME’s Activities overview](https://help.gnome.org/gnome-help/shell-introduction.html) brings windows, search and workspaces together, with [Mutter](https://mutter.gnome.org/) managing windows. [KDE Plasma](https://kde.org/plasma-desktop/) lets you assemble panels and widgets and [script KWin](https://develop.kde.org/docs/plasma/kwin/). My experiment goes deeper into a smaller set of apps. I can edit the way every built-in window draws, how the file picker grants access and what a graph does with a question in the same project.

| Design choice | What I get | What I give up |
| --- | --- | --- |
| One Swift renderer for the shell and built-in apps | Shared type, menus, shortcuts, shadows and window controls | A crash or a slow draw can affect several tools at once. |
| [Patched labwc](native/windowserver/README.md) on Wayland | A Linux window can sit between two windows from the same Swift surface. | Maintaining compositor patches takes work. Apps with their own title bars can still look different. |
| Spotlight and a shared menu bar | Applications, Files, Actions and Clipboard are a shortcut away. | File results cover the desktop’s indexed items. Linux app menus and shortcuts vary. |
| Linux apps start isolated | Separate app data, recognized browsers online by default, other apps offline, explicit file selection | Software rendering costs CPU. Browsers can be set to Isolated. The modes Downloads and My Files keep an app’s real profile and hardware acceleration behind weaker walls. Account mode, Terminal and the separate GNOME session have broader access. |
| Built-in Calculator, Preview and Settings | A graph redraws while you type. An album photo can open in Preview as an editable copy. | They cover everyday use, not symbolic algebra or layered photo editing. Photo edits use extra storage. |
| A personal Arch setup | I can test small changes to the whole experience quickly. | Packaging, graphics drivers, assistive technology and third-party app compatibility need more testing. |

### What I’m still testing

- Repeat launch, sleep, resume, scaling and display changes on physical machines. Check intermittent blank frames during test desktop transitions.
- Check real link handoff after login from several apps. Isolated Pacific Browser also needs the software rendering update in 3.0-6.3. Older builds can display a blank page.
- Verify Bluetooth pairing with a physical accessory and a PIN prompt, then reconnect after sleep and a fresh login. Test firewall changes on a dedicated machine with administrator approval and a recovery path. Reviewing a sample rule only exercises the UI.
- Check Orca speech, input method composition and keyboard access in more windows. Exercise failures during writes separately from draft recovery. Treat app isolation as experimental.

## Measured response

I ran three fresh Native 0.4.0-63 sessions on a 1280 × 840 headless Wayland output at 60 Hz and 1× scaling, using software rendering. Each run switched between two Settings rows ten times and between two lessons of Calculator’s former Study view ten times. The test read back the selected row after each click. No screen recorder was running.

| From pointer press to frame submission | Clicks | Median | 95th percentile | Slowest |
| --- | ---: | ---: | ---: | ---: |
| Settings | 30 | 7.86 ms | 12.77 ms | 14.32 ms |
| Calculator Study | 30 | 10.92 ms | 13.26 ms | 15.59 ms |

Time from launching the isolated Swift process to its first submitted frame was 794 ms, 773 ms, 891 ms across the three runs. This launch test omits the full login and host services.

The [timer](native/Swift/Bridge/Bridge.c) starts in the input handler and stops when the next `eglSwapBuffers` returns. It excludes hardware input delay and the time until pixels appear on a monitor. These numbers describe two interactions on one machine. They don’t measure frame rate, overall desktop latency or performance relative to GNOME or Plasma.

[Raw samples, renderer and binary hash](docs/showcase/response.json) · [Test code](native/tests/desktop_response.py) · [Launch harness](native/tests/profile.py)

<details>
<summary>Repeat the measurement</summary>

Use sibling Native and Desktop checkouts. Build Native, or extract the package and point `Native/Packages/native-build` at the extracted `usr/lib/pacific-native`. From Native, run the script with Pilot, a working headless Wayland setup and Pillow installed.

```sh
PACIFIC_PILOT_VIEW=0 python3 -IB native/tests/desktop_response.py ../Desktop native > results.json
```

</details>

### Menu bar idle work

With **Animate logos** on, the N now pulses once when you move the pointer over it or switch to it. The [motion code](native/Kit/Style/Logo.swift) stops requesting frames after five seconds, even under a parked pointer. The three gradients each play one cycle. [The gallery test](native/tests/settings_logos.py) checks both the visible result and the Wayland updates between screenshots.

| Renderer | Idle CPU on 0.5.0-103.2 | Idle CPU on 0.5.0-104.1 | Surface damage requests per 10 s, before → after |
| --- | ---: | ---: | ---: |
| Software, Pixman | 53.8% | 0.1% | 104 → 0 |
| GeForce RTX 5080, Vulkan compositor | 1.6% | 0.0% | 102 → 0 |

Each entry is the median of three fresh private desktops on a 1280 × 840 headless Wayland output at 60 Hz and 1× scale. Each run launched and closed a terminal, settled for five seconds and then idled for ten. CPU is the change in user and system ticks for the compositor, shell and persistent descendants as a share of one core. The software runs ranged from 53.6–54.0% before to 0.0–1.0% after. With the old animation switched off, software rendering used 0.1% at the median. One accounting tick is about 0.1 percentage point here. A reading of 0.0% means no ticks were recorded in that interval. These measurements exclude physical display output and GPU utilization.

A pair of software captures taken 750 ms apart on the previous build differed at just 72 pixels inside the N. The Wayland trace still showed a 1280 × 840 damage rectangle roughly every 101 ms. Active animation still submits full frames. The saving comes from stopping that timer at rest.

### Finder and Spotlight file search

On a 1280 × 840 private Wayland desktop at 60 Hz, 1× scale and software rendering, I compared an optimized build of 0812fc1 with the optimized 102.1 package. Both searched 12,000 generated text files in 15 folders. Fixed modification times put files in the same recent order on both runs, with names out of alphabetical order. The same timer measured key press to frame submission. Numbers are medians in milliseconds with the observed range in parentheses.

| Search | Keys per build | 0.4.0-101.1 | 0.4.0-102.1 |
| --- | ---: | ---: | ---: |
| Finder, all reports sorted by name | 6 | 166.4 (162.5–212.4) | 15.6 (14.9–21.4) |
| Finder, typing a query absent from the reports | 12 | 20.2 (16.8–23.9) | 7.2 (6.8–11.6) |
| Spotlight Files, no matches | 12 | 33.4 (25.6–46.5) | 8.0 (7.3–10.1) |
| Spotlight Files, first 100 results | 6 | 9.6 (8.6–11.1) | 8.4 (8.2–13.5) |

The first Finder key after refresh took 17.8 ms and 13.6 ms respectively, including index preparation. The other samples use the warm index. Sort cost depends on the order of the names. These timings cover search and rendering with ASCII filenames. They exclude disk enumeration and physical display latency.

[Swift](native/Swift/Files/FileNameIndex.swift) packs lowercase titles once per file list and computes a stable sort key once per row. The [C++17 matcher](native/Swift/Bridge/FileNames.cpp) checks the packed names in order and stops at the requested count. Swift handles Unicode comparisons. No index is written to disk.

[Raw samples](docs/showcase/file-search.json) · [Measurement](native/tests/file_search_response.py) · [Rename and privacy checks](native/tests/file_search.py)

To repeat, build each checkout with `native/build.sh "$PWD/Packages/native-build"` and `native/windowserver/build.sh`, or point `Packages/native-build` at the extracted `usr/lib/pacific-native`. From the newer Native checkout, run `PACIFIC_PILOT_VIEW=0 python3 -IB native/tests/file_search_response.py ../Desktop path/to/native evidence` separately for each build with a fresh evidence directory.

## Inside Pacific UI

I build windows and controls in Swift. I use C++ where an existing library or measured bottleneck calls for it. .NET remains an option for future work.

Finder and Spotlight already share a [C++ filename matcher](native/Swift/Bridge/FileNames.cpp). Swift handles Unicode comparisons and displays the results. [See the search timings for 12,000 files](#finder-and-spotlight-file-search). Pacific Browser also uses C++ to connect its Swift tabs to Chromium.

Editor opens `.txt` files in JetBrains Mono so space-padded columns line up. Use **Mono** to switch to proportional text for reading prose. This switch leaves the document unchanged.

For local HTML, [Editor’s Web View](native/Swift/Apps/TextEdit/WebView.swift) uses an [offline preview](native/host/files/document_decode.nfiles) with page scripts and network access disabled. Live pages open in a separate browser.

The Native session draws built-in tools with [PacificNativeKit](native/Kit/). Swift supplies the window geometry to the compositor. A host broker checks requests that need access outside the desktop. Standalone Swift applications such as Roller and Pacific Installer use PacificApp. One AT-SPI test exercises both toolkits.

[Architecture diagram for Native, Hybrid and Setup](docs/nautica-os.svg)

## Current source

See the [application registry](native/Info.plist) for the version and build number in this checkout. Open [Pending Work](native/AI.md#pending-work) for audits, patch reviews and unfinished changes.

Native runs Swift desktop tools in an isolated workspace. The host broker handles requests from other applications. Finder supports file and folder selection, filters, previews, drag and paste. Open requests default to read access. A portal cannot restrict an application that already has full account access.

Editor keeps formatting tools and editing state per tab. Registered Swift viewers get first choice unless you explicitly select another app. If a Linux viewer is needed, Finder can draft a request for a Swift alternative. Review the request before sending. [Connect Nautica AI](native/AI.md) to Claude, Codex, Ollama, LM Studio or your own compatible endpoint.

Open the [Calculator guide](docs/Calculator.md) for its keys, history and graphs.

## Screenshots and recording

Use Command (the Windows key on a PC keyboard) with Shift. Press **3** for the whole screen, **4** to drag an area or **4 then Space** to choose a window. Add Control to copy instead of saving, then paste with Command V. Escape cancels selection. **5** or **Print Screen** opens the toolbar. Choose the save folder, timer and thumbnail behavior in **System Settings → General → Screenshots**. New profiles save screenshots to the Desktop. Existing folder choices are preserved.

A Native login can record the screen to a silent MKV on its Desktop with `wf-recorder`. Select **Stop Recording** when finished. A windowed preview cannot record the host screen.

[Structure and goals](docs/Pacific-OS.md) · [Installation and recovery](docs/Native-install.md) · [Desktop guide](native/README.md) · [Component coverage](docs/Native-components.md) · [Update review](native/updates/README.md)

## Try it

On an existing Arch system, build Native from the current source. The earlier showcase release contains screenshots and recordings.

The separate [Native-only ZIP](installer/Native-offline.txt) is a local build for a compatible Arch system. Only this ZIP uses `Install.sh` with a capital I.

To build from a trusted checkout, follow the [source prerequisites](docs/Native-install.md#source-installation), including the pinned labwc archive. Run the commands below from the repository root.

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

* [The map of all folders](docs/Modules.md) says what belongs where.
* [Swift](native/Swift/) contains the shell, apps, renderer and a C bridge to Linux graphics and input APIs.
* [PacificNativeKit](native/Kit/) contains reusable Swift widgets, preferences, geometry and application models. Its metrics and [vector symbols](native/symbols/) are kept in this repository.
* [Native services](native/) use Python for policy checks, local service adapters and session setup. The [application registry](native/Info.plist) lists the built-in Swift views. App exceptions start disabled.
* [Tests](native/tests/) include layout fixtures and service checks. Run `python3 -IB -m unittest discover -s native/tests` for the service suite. The package build also runs the Swift tests.
* [Installer](installer/) and [system tools](system/) prepare Arch packages and the offline ZIP. The Swift renderer runs independently of GTK. The package includes host tools that require GTK 3.

[Report a security issue](SECURITY.md). The [Native checks](.github/workflows/native-checks.yml) look for credentials in the checked-out revision and run portable security tests. Dependabot can monitor the workflow’s GitHub Actions. For Arch dependencies in the [package recipe](native/PKGBUILD), use [Software Update and patch review](native/updates/README.md).

Keep local packages, disk images and machine-specific data private. Review [the selected icon sources](native/artwork/README.md) and [wallpaper credits](assets/LumenOS.txt) before redistribution.
