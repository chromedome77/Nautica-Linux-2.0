# ![Nautica OS · Native desktop](docs/showcase/nautica.svg)

## Nautica Linux 2.0

**Play a track while you work.** Open a song in Music, click **Playlist** to hide the queue, then drag the side of Player inward. The small window keeps the timeline, volume and playback controls in reach.

[Build the Native desktop](docs/Native-install.md#source-installation) · [Explore built-in apps](native/README.md) · [Browse 25 standalone apps](https://github.com/chromedome77/Nautica-Linux-2.0/tree/main) · [Inspect the audio path](native/host/media/media_service.nmedia)

| Keep Player beside your work | Listen on headphones |
| --- | --- |
| [![Compact Player with the queue hidden, a blue pause button and 3D selected](docs/showcase/player-compact.png)](docs/showcase/player-compact.png) | [![Player with the Stereo and 3D Surround headphone choices open above the playlist](docs/showcase/player-output.png)](docs/showcase/player-output.png) |
| Click **Playlist** again to see upcoming tracks. | Open **Stereo** and choose **3D Surround (Headphones)**. Return to **Stereo** at any time. |

This repository contains the Native source for Nautica OS, an experimental Swift desktop for Arch Linux and Wayland. The [package recipe](native/PKGBUILD) builds **Native 0.5.0-148.1**. The Player screenshots show 147.1 running in a private test desktop with sample files. The companion Hybrid desktop and Setup installer are separate private projects.

Player sends 48 kHz stereo to the desktop audio server. The optional [headphone renderer](native/host/media/spatial_audio.nmedia) uses the system KEMAR profile to position virtual speakers around the listener. It works with stereo and up to 5.1 surround channels. Other applications keep their own sound settings.

### Calculator in motion

**Which ring passes in front?** Rotate three rings around a gold sphere in Calculator. Hide two rings, turn them back on and follow the blue one through the others.

[![Calculator rotating blue, red and green rings around a gold sphere, then isolating the green ring](docs/showcase/rings.gif)](docs/showcase/rings.mp4)

[Watch the full recording](docs/showcase/rings.mp4) · [Try the four equations](docs/Calculator.md#three-rings-and-a-sphere) · [Open the still image](docs/showcase/calculator-3d.png) · [Build Native](docs/Native-install.md#source-installation)

Recorded in **Nautica OS Native 0.5.0-143.1** on a test desktop.

## A tour of my test desktop

| Put a nebula on the desktop | Keep your place in Finder |
| --- | --- |
| [![Pictures showing the Orion Nebula selected as the wallpaper](docs/showcase/pictures-orion.png)](docs/showcase/pictures-orion.png) | [![Calculator in front of Finder’s Applications folder with the Dock on the left and Earth behind both windows](docs/showcase/finder-calculator.png)](docs/showcase/finder-calculator.png) |
| Choose an image in Pictures and click **Set as Wallpaper**. | Open Calculator over Applications. Its menus take over the top bar while Finder stays open underneath. |

These two views show **Native 0.5.0-119.1**. The Orion Nebula (NASA, ESA and the Hubble team) and Earth (NASA) images come from the COSMIC collection. Select any screenshot for a closer look.

### Which stations recorded kelp?

[![Quick Look showing 13 Pacific stations in depth order with three matching observations highlighted](docs/showcase/quick-look-tables.png)](docs/showcase/quick-look-tables.png)

On Native 0.5.0-143.1, open the [sample CSV](docs/showcase/coastal-survey.csv) in Finder with **Space**. Click **Depth (m)**, filter for `Pacific` and press **⌘F** to find `kelp`. Double-click a cell to edit it. [Quick Look controls and limits](native/README.md#quick-look-tables)

### What if Arch won’t start?

| Pause the countdown | Open Recovery Desk |
| --- | --- |
| [![Nautica boot menu with Arch Linux selected and Hardware tools and recovery choices below it](docs/showcase/startup.png)](docs/showcase/startup.png) | [![Recovery Desk with System Check, Files, Hardware report and Boot Log on a lighthouse desktop](docs/showcase/recovery-desk.png)](docs/showcase/recovery-desk.png) |
| Press **Space** to pause. Press **Delete** at the wave menu to open Hardware tools. | Press **Enter** in Hardware tools. Read the boot log offline while internal drives stay unmounted. |

These virtual machine captures show [workstation startup 1.2.0](boot/startup/workstation.md), a separate project. Setup 1.3.0 ships **Native 0.4.0-40.1** without this menu. Keep a working login and independent recovery media.

### What survives a renderer failure?

The graphical login test typed `nauticaltest` in TextEdit on 116.1, powered off the VM and upgraded the same writable disk to 119.1. It appended `upgrade`, killed the renderer and typed `continued` after the replacement opened the draft. Both edits landed at the saved insertion point without moving the cursor.

| Before the upgrade · 116.1 | After the forced exit · 119.1 |
| --- | --- |
| [![TextEdit with the saved draft nauticaltest and the caret at the end](docs/showcase/draft-116.png)](docs/showcase/draft-116.png) | [![TextEdit with nauticaltestupgradecontinued, the recovery notice and Find open](docs/showcase/recovered-119.png)](docs/showcase/recovered-119.png) |

An independent accessibility client opened **Find** after the restart. The test then signed out and back in through GDM. This checks one document and a replacement renderer in a virtual machine. Work since the last draft save can still be lost.

### Keyboard and assistive controls

Press **F7** to reach the active window’s controls, **Tab** to move, **Space** to activate and **Escape** to return. [AT-SPI](native/README.md#keyboard-and-assistive-technology) defaults to off. Read-only mode reports controls. A separate action mode lets trusted clients select visible Finder items, change views, press Calculator keys and open Editor Find. That mode also exposes visible filenames and the Calculator display. It cannot approve dialogs.

<details>
<summary>Earlier screenshots and silent recordings</summary>

The [desktop](docs/showcase/desktop.png), Appearance, [solid wallpaper palette](docs/showcase/wallpaper.png) and graph below show Native 0.4.0-75. The recordings show earlier builds at normal speed. All use test desktops and sample data. The Earth and ocean bloom backgrounds are NASA images from the COSMIC collection.

| [Window themes](docs/showcase/themes.mp4) | [Firewall controls](docs/showcase/firewall.mp4) |
| --- | --- |
| [![Appearance with an Acrylic frame and live window preview](docs/showcase/themes.png)](docs/showcase/themes.png) | [![Dark firewall panel showing sample services and ports](docs/showcase/firewall.png)](docs/showcase/firewall.png) |
| See the Lagoon frame color in dark mode, then inspect the [menu bar](docs/showcase/menu-bar.png). | Switch between runtime and saved rules. Review adding a port and removing a rule. The demo uses simulated firewalld state and cancels both changes. |
| **[Study and 3D graphs](docs/showcase/graphs.mp4)** | **[Spotlight and moving windows](docs/showcase/motion.mp4)** |
| [![Calculator plotting concentric ripples from a radial cosine function](docs/showcase/graph.png)](docs/showcase/graph.png) | [![Spotlight open over Pictures with the Applications category selected](docs/showcase/spotlight.png)](docs/showcase/spotlight.png) |
| Go from [quadratic roots](docs/showcase/roots.png) to a [tangent](docs/showcase/tangent.png), then [plot a function](docs/showcase/study.png) and turn the surface. | Launch Pictures, filter Spotlight to Applications, open Calculator, drag it in front and minimize it. |

| **[Bluetooth discovery](docs/showcase/bluetooth.mp4)** | **[Editing in Pictures](docs/showcase/pictures.mp4)** |
| --- | --- |
| [![A saved keyboard and a nearby headset during a simulated discovery scan](docs/showcase/bluetooth.png)](docs/showcase/bluetooth.png) | [![Preview showing image adjustment controls and a tone curve](docs/showcase/preview.png)](docs/showcase/preview.png) |
| Stop a scan, start another and pair sample headphones. This tests the interface with a simulated adapter. | Open the [gallery](docs/showcase/pictures.png), select a wallpaper and adjust or [crop a copy](docs/showcase/crop.png). |

</details>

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
| Built-in Study, Preview and Settings | A question can redraw a plot. An album photo can open in Preview as an editable copy. | Local math recognition covers selected forms. More open-ended questions can require an AI provider. Photo edits use extra storage. |
| A personal Arch setup | I can test small changes to the whole experience quickly. | Packaging, graphics drivers, assistive technology and third-party app compatibility need more testing. |

### What I’m still testing

- Repeat launch, sleep, resume, scaling and display changes on physical machines. Check intermittent blank frames during test desktop transitions.
- Check real link handoff after login from several apps. Isolated Pacific Browser also needs the software rendering update in 3.0-6.3. Older builds can display a blank page.
- Verify Bluetooth pairing with a physical accessory and a PIN prompt, then reconnect after sleep and a fresh login. Test firewall changes on a dedicated machine with administrator approval and a recovery path. Reviewing a sample rule only exercises the UI.
- Check Orca speech, input method composition and keyboard access in more windows. Exercise failures during writes separately from draft recovery. Treat app isolation as experimental.

## Measured response

I ran three fresh Native 0.4.0-63 sessions on a 1280 × 840 headless Wayland output at 60 Hz and 1× scaling, using software rendering. Each run switched between two Settings rows ten times and between two Study lessons ten times. The test read back the selected row after each click. No screen recorder was running.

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

For local HTML, [Editor’s Web View](native/Swift/Apps/TextEdit/WebView.swift) uses an [offline preview](native/host/files/document_decode.nfiles) with page scripts and network access disabled. Live pages open in a separate browser.

The Native session draws built-in tools with [PacificNativeKit](native/Kit/). Swift supplies the window geometry to the compositor. A host broker checks requests that need access outside the desktop. Standalone Swift applications such as Roller and Pacific Installer use PacificApp. One AT-SPI test exercises both toolkits.

![How applications, Finder, Native, Hybrid and Setup fit together on Arch Linux](docs/nautica-os.svg)

## Current source

See the [application registry](native/Info.plist) for the version and build number in this checkout. Open [Pending Work](native/AI.md#pending-work) for audits, patch reviews and unfinished changes.

Native runs Swift desktop tools in an isolated workspace. The host broker handles requests from other applications. Finder supports file and folder selection, filters, previews, drag and paste. Open requests default to read access. A portal cannot restrict an application that already has full account access.

Editor keeps formatting tools and editing state per tab. Registered Swift viewers get first choice unless you explicitly select another app. If a Linux viewer is needed, Finder can draft a request for a Swift alternative. Review the request before sending. [Connect Nautica AI](native/AI.md) to Claude, Codex, Ollama, LM Studio or your own compatible endpoint.

Open [Calculator’s study guide](docs/Calculator.md) for the tape, practice problems, plots and math tutor.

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
