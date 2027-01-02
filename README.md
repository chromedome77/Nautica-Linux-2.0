# Nautica Linux 2.0

![Nautica OS Native desktop](docs/showcase/nautica.svg)

> **Highly Experimental** · [Native desktop](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4) for Arch Linux and Wayland · [Standalone apps](Apps/)

I’ve always wanted a Linux desktop with the look and feel of macOS. After building a few Swift apps that worked well, I started wondering what it would take to build the desktop around them. I wanted Finder, a shared menu bar and familiar window controls, with a Linux shell always within reach.

That’s how **Nautica OS** started. It’s my personal desktop, and I design and test it with Codex and Claude on one machine. One of my latest experiments is [Nautica Network](nautica-network/), a Rust service I can control from the same Swift Settings window.

[Inside Nautica](#inside-nautica) · [3D players](#players-you-can-pick-up) · [What stands out](#what-stands-out) · [Try it](#try-nautica) · [Field notes](#follow-a-field-notebook) · [Network](#network-and-privacy) · [Themes & icons](#title-bars-and-icons) · [Swift & Codex](#from-swift-source-to-an-app) · [Filesystem](#where-the-files-live) · [Recovery](#getting-back-to-work) · [30 apps](#apps)

![Nautica OS with a coastal survey in Editor beside a photograph of Earth from orbit in Preview, with a vertical letter Dock](docs/tour/fieldwork.png)

*Editor shows three kelp sites from a Markdown notebook. Preview keeps the photograph open beside the measurements.*

## Inside Nautica

These nine projects range from controls I use every day to a kernel I’ve only booted in a virtual machine.

*January 2027 · [Native 0.5.0-217.1](https://github.com/chromedome77/Nautica-Linux-2.0/tree/aa6bf82cd62501f001dce9025d0220727649daca) · Open the [HTML edition](docs/inside-nautica.html) from a local copy.*

### Where’s that sound coming from?

![A sound wave passes through an amber lens and branches into three paths.](docs/showcase/signal.svg)

A video starts playing in the browser halfway through an album. In **Settings → Sound**, I can mute the browser and let the song play on. Next I’d like to hear the video in my headphones while the music stays on the speakers.

| What works today | What I’d like next |
| --- | --- |
| **Audio routing**<br>Each playback stream has its own volume and mute controls. | Pick an output for each app and remember it. |
| **System-wide inspection**<br>Activity Monitor groups processes by app and shows open files, resource use and history. | Trace detached helpers back to the app that started them. |
| **Service manager**<br>Nautica AI can tell me which user and system services failed and what they do. | Browse dependencies and manage which services start at login or boot. |

### What survives a crash?

![One line crosses four overlapping window panes and continues over the waves.](docs/showcase/continuity.svg)

I gave Activity Monitor its own process and deliberately stopped the desktop shell. In [one test on a virtual display](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/docs/Creator-session.md), the shell came back in **327 milliseconds**. Activity Monitor stayed open the whole time.

| What works today | What I’d like next |
| --- | --- |
| **Independent apps**<br>The shell can restart. Most built-in apps still share its process. | Let a single app fail and reopen while the others keep running. |
| **Finder history**<br>Finder can undo file operations. Editor recovers drafts and Preview keeps the original photo. | Browse earlier versions of a file and restore one as a copy. |
| **OS updates**<br>[Safe Mode](#getting-back-to-work) helps after repeated login failures. In a virtual machine, Recovery Desk restored three damaged files. | Undo a whole upgrade while keeping documents edited since then. |

### How deep does Nautica go?

![A sounding line descends from a low sun through layers of blue water.](docs/showcase/depth.svg)

I wanted to see how much I could change behind the Network panel without moving a single control. The same Swift interface talks to NetworkManager on my desktop and to a service I wrote in Rust in the lab.

| What I’ve tested | What remains |
| --- | --- |
| **[Rust networking](nautica-network/)**<br>Save a lab profile and reconnect. An offline VM tests DHCP, simulated Wi-Fi, WireGuard, encrypted DNS and automatic fallback to the original services. | Desktop authorization, automatic IPv6, full DNS support and recovery on hardware. |
| **Compositor**<br>A [custom build of Labwc](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4/native/windowserver) places Linux windows among Nautica’s own. | Handle drawing and input directly, with a display that can survive a shell crash. |
| **Workstation kernel**<br>A [custom Linux kernel](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4/boot/hardware) and an independent LTS kernel both booted in virtual machines. | Verify a cold boot, graphics, audio and sleep on physical hardware. |

I’d start with sound, services and inspection. Then I’d work on file history, independent apps and reversible updates. I want a reliable way back before I change what runs the network, draws the windows or boots the machine.

## What stands out

### Players you can pick up

I wanted a little playfulness in Nautica. With these 3D players, the same folder of music becomes a disc I can drop into a player, a station I can tune in on the radio or a cassette I can turn over. **My favorite progress bar is the tape itself.**

![Disc Deck, a white 3D disc player standing on the desktop. The lid closes, the case turns, its shadow moves, and a bubble with options opens beside it](docs/tour/player-in-motion.webp)

*[Disc Deck](disc-deck/) has no window. Drag to turn it, Option-drag to move the light, right-click and it faces you with a card of options beside it. Clicks beside it reach whatever is behind.*

![A clear cassette winding its tape from one reel to the other, turning over to side B and winding back](disc-deck/Cassette/InMotion.webp)

*[Cassette](disc-deck/Cassette/) really winds. The reels turn at tape speed, so the full one turns slower. Click the label to turn it over, and side B is on the back.*

![Four stereo stacks in cream, silver, black and walnut with glowing spectrum displays](disc-deck/StereoStack/Themes.png)

*[Stereo Stack](disc-deck/StereoStack/) is a whole hi-fi. The spectrum and the needles follow the sound, the knobs change it, and the tuner looks through the folders of your music. Its four sections come apart and snap together again.*

| Disc Deck in Ivory, Cream, Graphite and Navy | Cassette in Clear Red, Clear Blue, Smoke and Sea Glass |
| --- | --- |
| ![Four disc players with open lids, each in a different color and turned a little differently](disc-deck/Themes.png) | ![Four clear cassettes with red, blue, orange and green reels](disc-deck/Cassette/Themes.png) |

All three play the music in `~/Music`. They are 3D models built from the same parts and drawn by the same code. [Build them](disc-deck/README.md#build)

### Windows in three dimensions

![The F3 overview changing from a flat grid into a 3D stack of Finder, Calculator and Editor windows that is browsed and rotated](docs/tour/windows-in-motion.webp)

*Press **F3**, then **S**. Browse with the arrows, press **R** to rotate or **M** to move, and Return to open a window. This is in [Native](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4) since 0.5.0-182.1.*

### How it compares

[GNOME](https://www.gnome.org/) and [KDE Plasma](https://kde.org/plasma-desktop/) are far more complete, better tested and safer for daily work. Many of these ideas also exist somewhere on Linux as an extension or a separate tool. What I like here is having them built as one thing that I can take apart.

| Stack | What I can do here | What I’m used to elsewhere |
| --- | --- | --- |
| **3D objects** | Keep a device on the desktop, turn it, light it and play music with it. | Apps live in flat windows. |
| **Windows** | Lay every window out in a grid or a 3D stack, across up to eight desktops. | A flat overview. 3D effects come as add-ons or compositor effects. |
| **Shell and apps** | Use one Swift renderer for the Dock, menu bar, Finder, Editor, Calculator and Settings. Linux app windows sit between them. | The shell, file manager and settings are separate programs that share a toolkit. |
| **Network** | See traffic by app and address next to Wi-Fi, VPN, DNS and firewall rules in Settings. | Connection settings in one place, traffic and firewall in separate tools. |
| **App access** | Allow network or files **Once**, **Until Quit** or **Always**. [Isolation](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/README.md#applications-and-exceptions) is experimental. | Flatpak apps run in a sandbox. Apps from the distribution usually get my whole account. |
| **Files** | Press Space on a CSV, then sort, filter and search it without opening an app. | A preview, or a spreadsheet. |
| **Sound and video** | Set a level for each app and try 3D headphone sound in [Player](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/Media.md). | Per-app levels are common. Spatial sound usually takes extra setup. |
| **Looks** | Change title bars, frame colors, button sizes, menu bar and single Dock icons, with a preview first. | Themes and extensions, often from several authors. |
| **Making apps** | Double-click a trusted `.swift` file and it builds and runs. | Set up a project first, or write a script. |
| **AI at work** | Let an agent try a change on a private test desktop and see what it does. | The agent works in a terminal or an editor. |
| **Getting back** | Fall into [Safe Mode](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/README.md#safe-mode-with-networking) after two interrupted sign-ins. | Switch to a console and repair it by hand. |

**What it still lacks:** testing on other computers and graphics cards, a finished installer for the current version, proper screen reader checks, consistent menus for Linux apps, and years of other people finding my mistakes. A crash in the shared renderer can affect several tools at once. Disc Deck stays on one monitor while it is kept in front.

### Take the tour

[The tour](tour/) is a small website with five films from my test desktop and a player you can turn with the mouse. GitHub shows only its source, so download or clone this repository and open `tour/index.html`. It works offline.

## Try Nautica

This branch holds the [app collection](Apps/) and [PacificApp examples](sdk/PacificApp/). The experimental Swift desktop, built-in tools and host services live on [native-0.4](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4). [Build Native on Arch](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/docs/Native-install.md#source-installation) or, with Native installed on Wayland, try `/usr/bin/pacific-native window` from a host terminal. The desktop still uses Pacific names for packages, commands and file paths.

[Build an app](#build-plist-explorer) · [Run the checks](#verification) · [Credits](NOTICES.md)

**With Pacific installed**, run this from the checkout root to [play a round offline](#play-letterpress-lane) without compiling anything.

```sh
pacific open "$PWD/Letterpress Lane/Letterpress Lane.app"
```

## Follow a field notebook

From a local checkout, open the folder containing [Coastal survey.csv](docs/tour/Coastal%20survey.csv) and [Field notes.md](docs/tour/Field%20notes.md) in Finder. Select the CSV and press **Space**. Filter for `Complete`, click **Depth (m)** once and use **Find** to search for `kelp`. Press Return twice.

![Quick Look with 11 completed surveys sorted by depth and the third of three kelp matches selected at Gull Rock](docs/tour/quick-look.png)

*Gull Rock is the deepest of the three matches at 24 m and the coldest at 10.3 °C. Filtering narrows the rows. Find keeps the others visible for comparison.*

I use [Quick Look](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/README.md#quick-look-tables) because I can answer a question without rewriting the table. Saving an edited cell **does** change the original. In Editor, **Read** and **Edit** show the same Markdown, so I can check the table before saving and pick up an unfinished draft after signing in again.

<details>
<summary><strong>Check the result in Terminal and review the notes in GitHub Manager</strong></summary>

Right-click the folder and choose **Open in Terminal**. These two commands work on the included sample, whose fields contain no embedded commas.

```sh
grep 'Kelp forest' 'Coastal survey.csv' | sort -t, -k2,2n
cut -d, -f5 'Coastal survey.csv' | tail -n +2 | sort | uniq -c
```

![Guest Terminal showing three kelp stations ordered by depth and counts of completed and planned surveys](docs/tour/terminal.png)

*The shell finds 11 complete and 7 planned surveys. Drag a file onto [Terminal](native/README.md) to insert its escaped path before running a command.*

![GitHub Manager displaying a local patch that adds a return visit to Field notes.md](docs/tour/review.png)

*The return visit is the only addition in this sample Git checkout. I use [GitHub Manager](github-manager/) to read that patch before staging it. A commit includes everything already staged.*

</details>

<details>
<summary><strong>Find a window, work with pictures and sound, or graph an equation</strong></summary>

**Ctrl+Space** opens Spotlight. I use Files to find a document, Actions to reach a setting and Clipboard to recover something I just copied. Clipboard entries stay out of All. **F3** shows the desktops. **F7** moves focus to the active window’s tools, then **Tab**, **Space** and **Escape** navigate, activate and return.

![Pictures showing the local image library against an Orion nebula wallpaper](docs/tour/pictures.png)

*Pictures puts the library and Set as Wallpaper together. I use Adjust or Crop to open an editable copy in Preview and keep the original.*

**Image Capture** brings in a camera image. **Screenshots** gives me a thumbnail I can drag straight into Preview. I use **Stickies** for short reminders and the **Widget Gallery** for information I want to see behind my windows.

![Compact Player with a waveform, transport controls and a local audio file playing](docs/tour/player.png)

*Hide the queue in Player and narrow the window. I can still see the waveform and scrub through a local recording while I write. [Media pipeline](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/Media.md)*

![Calculator Graph displaying three interlocking colored rings around a sphere with the equations still visible](docs/tour/calculator.png)

*In Calculator, open Graph → 3D, enter [the four equations](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/docs/Calculator.md#three-rings-and-a-sphere), then drag to rotate. Hide the red and blue rings to see the sphere. I use Study when I want to change a value and see the steps update.*

</details>

## Network and privacy

When a page stalls, I want to know whether the link is busy, which app has connections open and what the app is allowed to reach. **System Settings → Network → Overview** puts the first two questions on one screen. Choose **15 s** for a burst or **2 min** for a longer view.

![Network Overview with separate blue download and green upload traces, median TCP delay, open connections by app and recent device activity](docs/tour/network.png)

*The blue peaks show downloads, the green line shows uploads and Browser has two open connections. These graphs, network names, addresses and events come from offline test data.*

**Highly Experimental · [Nautica Network](nautica-network/README.md#try-it)** — Use the Rust preview’s `nmcli`, `nm-online` and `resolvectl` to connect a virtual Ethernet adapter and check local DNS. [Rehearse automatic recovery](nautica-network/README.md#rehearse-recovery) in an offline VM. The host keeps its original services.

<details>
<summary><strong>Wi-Fi, Ethernet, VPN, DNS Shield and router information</strong></summary>

![Wi-Fi Details showing a sample WPA3 connection on channel 36, with TCP/IP, DNS, proxy and hardware panels](docs/tour/wi-fi.png)

*The Wi-Fi link reports 866.7 Mb/s. That is the negotiated link speed. The graph above measures traffic actually passing through the interface.*

- **Wi-Fi** puts Auto-Join next to known networks. Alt-click the menu bar icon to check the band, channel and security before changing anything.
- **Network → Connections** separates the active connection from its saved NetworkManager profile. In **Details** I can review DHCP or manual addressing, DNS, proxies, MTU and route metric. **OK → Apply** saves changes. Reconnecting may interrupt work.
- **Add Service** creates an Ethernet profile, bridge, active-backup bond or VLAN. Bridge and bond members are attached on the host.

![VPN and Filters showing Add WireGuard VPN and the manual NextDNS configuration with separate Test and Apply buttons](docs/tour/dns.png)

*I can test a DNS choice before applying it. A saved VPN also has a separate Connect step.*

**VPN & Filters** handles existing profiles and new single-peer IPv4 WireGuard profiles. **DNS Shield** can show network-provided NextDNS, use an automatic Control D filter or test a manually chosen resolver. Availability depends on host services.

The optional [UniFi integration](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/AI.md#router-kit-v1) reads site snapshots and recent WAN samples. I can review the fields locally before choosing whether to use them in chat.

</details>

<details>
<summary><strong>Traffic Monitor, firewall rules and per-app network access</strong></summary>

![Traffic Monitor in Live mode separating repeated sign-in failures, browser connections and firewall log entries from simulated data](docs/tour/traffic.png)

*Live keeps five minutes in memory. I start with the flagged rows, then switch from Summary to Ports. Sampling can miss short connections. Saving up to 30 days of local history is optional.*

![Firewall showing the public firewalld zone with Runtime selected, an mDNS service and a TCP port](docs/tour/firewall.png)

*The Runtime tab shows what applies now. Saved rules survive a reload. I check the zone and scope first because a port rule can affect several programs.*

Nautica uses the installed **firewalld** or **UFW** backend. [Network and Firewall](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/README.md#network-and-firewall) covers the differences, available logs and sampling limits.

![App Permissions for Blender with Once selected and the network choices Offline, Local only, Internet only and Unrestricted](docs/tour/app-permissions.png)

*I can give one application network access for one launch while keeping file access limited to selected files. Direct GPU is a separate choice.*

Search Settings for **App Permissions**. Choose **Once**, **Until Quit** or **Always**, then review the network, files, graphics and clipboard settings. Quit and reopen the app to use the new grant. [Application isolation](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/README.md#applications-and-exceptions) is experimental. Account shells have broader access.

</details>

<details>
<summary><strong>Bluetooth, audio and Control Center</strong></summary>

![Bluetooth Settings separating known accessories from nearby devices and showing the connected keyboard battery](docs/tour/bluetooth.png)

*The sample keyboard is already connected. I can see its battery before deciding whether to troubleshoot pairing.*

**Control Center** keeps Wi-Fi, Bluetooth, VPN, sound, display and Focus together. **Sound** lets me choose an output and adjust individual apps. BlueZ manages Bluetooth, and the audio controls use a PulseAudio-compatible server such as PipeWire with pipewire-pulse.

</details>

## Title bars and icons

I keep the Dock on the left so the full screen height is available for text. The five initials in **Dark Pastels** stand for **Finder, Applications, Terminal, Pictures and Calculator**. When two apps share an initial, I can give just one of them a picture.

![Appearance previewing an Acrylic title bar with a Lagoon frame on Finder, a save dialog and Quick Look](docs/tour/appearance.png)

*System Settings → Appearance previews three windows together. I set the window buttons to 18 pt with 30 pt spacing so they’re easy to target.*

Choose **Standard**, **Acrylic**, **Classic**, **Graphite**, **Crystal**, **Solid** or **Minimal**. Each remembers its colors and material settings. Compact themes also let you adjust button and tool spacing. In **Title bar actions → Customize**, reorder or hide tools for an app and change their artwork. **System Font** changes Native text independently of display scale.

<details>
<summary><strong>Save a theme and choose which menu bar icons appear</strong></summary>

![Bar Themes previewing Sea Glass on the menu bar and a Terminal title bar with Both selected](docs/tour/bar-themes.png)

*Choose Save Current before experimenting. Sea Glass can apply to the menu bar, title bars or both. Previous recalls the last look in this session.*

![Customize Menu Bar dialog with checkboxes for Desktops, VPN, Weather and Screenshot, symbol choices and reorder arrows](docs/tour/menu-bar.png)

*In Settings → Menu Bar → Customize Items, check the icons to show, use the arrows to reorder them and choose artwork for each item. Here VPN and Screenshot are visible.*

Right-click an empty part of the bar for **Customize Menu Bar**. **App Menus** controls menu items. **Colors**, **Icon spacing** and **Menu padding** tune the background and spacing. **Menu Bar Stats** adds processor and memory graphs, network rates and battery information. Hiding an extension’s icon leaves the extension running. [Bar settings](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/TitleBarThemes.md)

</details>

<details>
<summary><strong>Preview a Dock theme, customize one icon and set a profile picture</strong></summary>

![Dock Theme on the Icons tab with the System set previewed above ten icon set choices and the Apply button](docs/tour/dock.png)

*Go to Desktop & Dock → Dock theme. The preview shows pinned apps with the proposed set. Background and Texture change the shelf independently.*

![Icon Studio with Dark Pastels selected, a circular Calculator replacement and its proposed position in the Dock](docs/tour/icon-studio.png)

*Click a preview icon to open [Icon Studio](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/IconThemes.md). I changed Calculator alone. The Dock at the bottom of the preview shows the replacement before I apply it.*

Choose **This Icon** or **All Apps** for shape, size, background, tint and shadow. **Icon Library** searches by name, color or set. **Preview on Desktop** is temporary. **Revert** discards it and **Apply** saves it. Individual overrides survive a change of icon set.

![Users and Accounts confirming the round crop of Rowan from Letterpress Lane as a sample profile picture](docs/tour/profile.png)

*Users & Accounts → My Account → Choose Picture lets me check the crop. Native keeps a 128 × 128 image for the profile and leaves the original alone.*

</details>

## From Swift source to an app

I want to try a small utility while the problem is still in front of me. If it earns a place in the Dock, I want to keep the source and be able to rebuild it.

**Try the included [Counter](sdk/PacificApp/Examples/Counter/) on a Nautica development system with Pacific Swift.** Run this from the checkout root. Swift Package Manager builds the local dependencies and launches the example.

```sh
swift run --package-path sdk/PacificApp/Examples/Counter Counter
```

<details>
<summary><strong>Test two independent windows</strong></summary>

![Counter with a value of three in the first window and zero in a second window, where Reset and Subtract One are unavailable](docs/tour/counter.png)

*Click Add One three times and press Command-N. The second window starts at zero. Its Reset and Subtract One buttons stay disabled. The [Swift model](sdk/PacificApp/Examples/Counter/Sources/Counter/Counter.swift) defines when each action is available.*

</details>

### Automatic Swift builds and App Cook

1. **Run the source.** With the Pacific Swift file handler installed, double-click a trusted `.swift` file or run `pacific swift Notes.swift`. The launcher builds supported source in the background, opens the program and reuses the cached build until the source changes.
2. **Check the project.** For a trusted source folder named `MyTool`, `pacific convert MyTool --check` reports what the converter can handle. `pacific convert MyTool` adapts a copy and puts a successful build in `~/Applications`. Projects using unavailable frameworks or custom build phases may need porting. A compiled Mac app alone is insufficient.
3. **Keep the build.** I use **App Cook**, my automatic app builder, to review the compiler report and the file list. **Convert & Save** builds the app, archives the source separately and checks that both can be restored. I decide whether to install it afterward.

![App Cook reviewing a single Notes.swift source file beside the running Notes program, with a 20-word field note](docs/tour/app-cook.png)

*On the left, one file is ready to package. On the right, I ran that same file with `pacific swift` and typed a note. The Pacific toolchain is installed separately. App Cook is a local utility and its source is outside this collection.*

### Working with Codex in the background

I give Codex a specific job in a project folder and keep using the desktop while it edits, builds and tests. For Counter, I’d ask it to **add a Double button, disable it at zero, test both windows and show the diff before packaging**. That gives me a result I can check in a few clicks.

[Pacific Codex](Pacific%20Codex/) starts new chats read-only. **Edit workspace** allows changes in the selected project. I review extra access requests and inspect the resulting diff. Opening Swift source or pressing **Convert & Save** starts a local build. A Codex job starts with a separate request.

<details>
<summary><strong>See the workspace controls, viewer requests and app testing</strong></summary>

![Pacific Codex with the project editing checkbox selected and a draft asking for a Double button and independent-window tests](docs/tour/pacific-codex.png)

*The standalone Swift client shows the folder and edit permission beside a draft. This is an offline test conversation. The draft was never sent.*

![Nautica AI on Native with Codex selected, an unsent request for a CSV viewer and controls for Pending Work and AI Tools](docs/tour/nautica-ai.png)

*In Native, the separate Nautica AI window shows which provider will receive a question. Here the draft asks for a read-only survey viewer that handles tied depths.*

- **Finder** can suggest building a Swift viewer for an unfamiliar file type. Its initial draft describes the type. Review or copy the request before sharing anything.
- **Editor → Code Tools** lets me compare a proposed edit with the original. **Commit Changes** applies it to the open document. **Save** writes it to disk.
- **AI Tools → Inspect App Build** reads bundle and library information locally. [Test an App](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/AI.md#test-a-visible-window-with-codex) shares successive views of a chosen window area with Codex after approval. Covering windows can appear, too. A marked click needs **Click Once**.
- **File → [Pending Work](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/AI.md#pending-work)** keeps a local list of unfinished checks and handoffs. Opening it makes no model request.

</details>

## Where the files live

The name `/run/native-data` can be deceptive. Save a movie in Native’s own Videos folder and it is still there after logout. The session and the host see the same file through different paths.

| What I’m looking for | Where I look |
| --- | --- |
| The desktop launcher | `/usr/bin/pacific-native` leads to `/usr/lib/pacific-native/start.py`. |
| The Swift desktop | The package installs `/usr/lib/pacific-native/PacificNative`. The session sees it read-only at `/opt/pacific-native/PacificNative`. |
| A personal movie | `/run/native-data/Videos/Dive.mp4` inside Native is `~/.local/share/pacific-native/Videos/Dive.mp4` on the host. |
| Settings and interrupted edits | `Preferences/` holds property lists and `Unsaved/` holds Editor drafts under that same private data folder. |
| A running player | `/run/player/` carries temporary playback state. The movie stays in its original folder. |
| A converted app | `~/Applications/MyTool.app/Contents/` contains `Info.plist`, the launcher in `MacOS/` and bundled libraries in `Frameworks/`. |

Finder can also show shared account folders alongside Native files. Shared files keep their original locations and follow the access granted to that folder. I check which copy I’m editing before replacing anything.

<details>
<summary><strong>Follow an installed file back to its package and source</strong></summary>

On the Arch host, these read-only checks identify the launcher and the package that supplied the video decoder.

```sh
readlink -f /usr/bin/pacific-native
pacman -Qo /usr/lib/pacific-native/pacific-video
```

[Trace the decoder](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/docs/System-files.md) from C++ source to the installed binary. [The package recipe](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/PKGBUILD) shows what lands under `/usr`. My build workspace keeps the following directories separate so a local reinstall can use a verified package and a rebuild can start from its matching source.

```text
~/Projects/NauticaOS/
├── Native/          Swift desktop, compositor integration and host services
├── Desktop/         Pacific tools and the shared release record
├── Setup/           Installation work
├── Packages/Apps/   Verified application packages
└── Sources/         Source snapshots retained for rebuilding
```

This is a workstation layout. A clone of `main` contains the app projects and SDK examples. It excludes the private archives, account data and machine-specific installation files.

</details>

## Getting back to work

**A display failure can take away the very pointer needed to undo the change.** That is why I want the display to prove it is usable before keeping variable refresh rate (VRR) on.

![Displays on a simulated monitor asking the user to move the pointer and click Accept, with 14 seconds remaining](docs/tour/variable-refresh.png)

*After enabling VRR, move the pointer and click Accept within 15 seconds. Escape, Turn Off or no answer requests Off. This rehearsal uses a simulated display. A disconnected monitor or failed process can prevent restoration.*

**If the desktop won’t stay open**, [Safe Mode with Networking](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/README.md#safe-mode-with-networking) starts automatically after two interrupted sign-ins lasting under 20 seconds each. A clean logout or 20 seconds of continuous operation clears the count. A failure before sign-in does not count.

1. Keep networking and try GPU acceleration first. Request fixed refresh, preferring 60 Hz at the current resolution when available. Skip login apps, extensions and automatic window and draft reopening.
2. If that fails, try software rendering.
3. If needed, request Pixman for the outer window server as well.

This gives me a simpler desktop for inspecting the problem. **Safe Mode preserves preferences and the installed build.** Reaching it does not identify a bad setting or prove an older configuration was restored. An optional sign-in shortcut selects Safe Mode manually. Choose **Nautica OS Native** to return.

### Recovery Desk

When the installed session cannot help, the separate [workstation startup menu 1.3](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/boot/startup/workstation.md) offers an independent LTS Recovery Desk and text console. The menu is an optional workstation build. Setup 1.3.0 ships without it.

![Recovery Desk running in memory, with Terminal, Repair Arch, Files and Boot Log available over a lighthouse and harbor illustration](docs/tour/recovery.png)

*The desk starts offline in RAM. Press 7 for a temporary Bash shell with tools such as `lsblk` and `findmnt`. Press A for the separate Repair Arch sign-in.*

On a configured workstation, **Repair Arch** verifies the target and authenticates a local administrator before automatically mounting the matching Arch root read/write at `/mnt`. Changes there persist. Other partitions, including EFI, stay unmounted. Use `findmnt /mnt` to check the mount and `exit` to sync and return to the desk. The standalone preview has no installation binding.

<details>
<summary><strong>See the startup picker and hardware checks</strong></summary>

![Nautica EFI picker paused on Recovery Desk with the ordinary Arch, hardware, text console and alternate Arch options visible](docs/tour/startup.png)

*When the waves appear, an arrow pauses and moves the selection. Space pauses in place. The normal countdown starts Arch after two seconds, with a short extra wait for a late USB keyboard.*

![Nautica Startup diagnostics passing a 32 MiB memory spot check and a recovery file checksum check](docs/tour/hardware.png)

*Delete opens Hardware tools from the picker. This virtual machine passed a small memory sample and the recovery image’s file checks. These checks cover only the tested memory and files.*

The [startup rehearsal](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/boot/startup/README.md) uses a disposable virtual disk. Keep a working login and independent recovery media. The workstation menu preserves the previous startup choices.

</details>

<a name="app-directory"></a>

## Apps

[Install Naut](Naut/README.md) to browse the catalog, check dependencies and review per-user installation plans.

The [30 standalone apps](Apps/) are a selection. Many more tools live in [Native](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/README.md), including Activity Monitor for finding a busy process, Nautica Care for checking recent faults, System Report for hardware details, Storage for finding large folders and Voice Recorder for capturing a quick note. The [module map](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/docs/Modules.md) follows those features into the source.

[Files and utilities](#files-and-utilities) · [Internet and communication](#internet-and-communication) · [Development and system tools](#development-and-system-tools) · [Games and experiments](#games-and-experiments) · [System stacks](#system-stacks) · [Build notes](BUILDING.md)

### Files and utilities

![Plist Explorer with sample Finder settings expanded to show item types and a Favorites array](docs/showcase/plist-explorer.png)

*When a setting looks right but behaves strangely, I check its type. Here Favorites is an array, and its children are strings. [Build Plist Explorer](#build-plist-explorer)*

| App | Why I use it |
| --- | --- |
| [Plist Explorer](desktop-apps/PlistExplorer/) | Keep types intact while editing nested values or moving between XML and binary plists. |
| [Roller](desktop-apps/Roller/) | Test a ZIP and pull out one missing file without unpacking the whole project. |
| [Pacific Installer](desktop-apps/Installer/) | Check the launcher, contents and dependencies of a Debian, RPM or Arch package before repackaging it. |
| [Archive](utilities/Archive/) | Browse and unpack a bundle in a small, separate Swift window. |
| [Disk Map](disk-map/) | Measure folders, separate active Nautica sources and find older disk images in a window or Terminal. |
| [Legacy App Removal](utilities/Review/) | Compare an old package with running programs and dependencies before considering removal. |
| [Passwords and Keys Swift](utilities/Passwords/) | Check keyring labels and manage entries the utility created. |
| [Shoal](shoal/) | Keep a Fish shell available in its own window alongside the built-in Terminal. |

<details>
<summary><strong>Inspect a ZIP and a package before extracting anything</strong></summary>

![Roller listing five entries inside a Field Notes archive with selection controls](docs/showcase/roller.png)

*In Roller I can choose just `Tide table.csv` and click Extract Selected.*

![Pacific Installer showing a sample Debian package, its launcher and two files](docs/showcase/installer.png)

*Pacific Installer lists what a conversion would carry over. A successful conversion still needs a launch test.*

</details>

### Internet and communication

| App | Why I use it |
| --- | --- |
| [Pacific Browser](browser/) | Keep Chromium browsing, bookmarks and the reading list in the Swift desktop interface. |
| [Tern](Tern/) | Read text and follow links in Reader when full Chromium isolation is unavailable. |
| [Tern WebKit](Tern-WebKit/) | Open private tabs, request a Windows 11 or iPhone layout and save extensions with their developer FAQ. |
| [ChatGPT Swift](chatgpt-swift/) | Keep a ChatGPT session in a dedicated WebKit window beside the document. |
| [Claude Swift](utilities/Claude/) | Keep Claude in a separate PacificWeb window while comparing answers. |
| [Citrix Desk](Citrix%20Desk/) | Find remote apps, start email setup or open an ICA file with Citrix Workspace. Swift, Rust and C++. |
| [Mara](Mara/) | Review local reports about changes, service problems and crashes before enabling notifications. |

<details>
<summary><strong>Read a sample system report in Mara</strong></summary>

![Mara showing a simulated Chromium crash report and a change in login apps](docs/tour/mara.png)

*The sample report puts a browser crash and a changed login item in separate sections. I can investigate each observation without assuming one caused the other.*

</details>

### Development and system tools

| App | Why I use it |
| --- | --- |
| [GitHub Manager](github-manager/) | Check a local diff, stage exactly the intended files and inspect history before pushing. |
| [Pacific Codex](Pacific%20Codex/) | Keep a coding job open in its project folder while I review another change. |
| [Nautica VM Manager](vm-manager/) | Check a guest’s memory, disks and networking before trying a boot experiment. |
| [Package Monitor](package-monitor/) | Follow a dependency back to the app that needs it, check signatures and advisories, and review 32-bit support. |
| [Adaptive Engine](adaptive/) | Inspect how resource pressure changes desktop behavior on this machine. |
| [PacificBench](benchmark/) | Compare individual workloads with sustained load and check the computed answers. |
| [Tidefetch](Tidefetch/) | Get an OS and graphics summary for troubleshooting. Review the account and host fields before sharing. |
| [Open Native](Open%20Native/) | Try an installed Native session in a window while keeping the current desktop open. |
| [Pacific Film](Pacific%20Film/) | Record a repeatable walkthrough on a private test desktop without exposing personal files. |

<details>
<summary><strong>Trace a dependency and check a virtual machine before startup</strong></summary>

![Package Monitor explaining why an SVG renderer appears as a new dependency in a sample upgrade](package-monitor/Images/overview.png)

*The sample upgrade adds resvg. Requested by points to fcft, the package that needs it. The local advisor can explain an entry while I review the plan.*

![Nautica VM Manager showing a powered-off Nautica OS guest, virtual hardware and offline networking](vm-manager/Images/Overview.png)

*The guest is off. This is when I check its virtual hardware and decide whether it needs network access.*

</details>

### Games and experiments

| App | Why I use it |
| --- | --- |
| [Letterpress Lane](Letterpress%20Lane/) | Play a word game offline and choose from six levels of computer play. |
| [Pawprint](Pawprint/) | Solve a daily logic puzzle using row, column, color and diagonal clues. |
| [Tidepool](tidepool/) | Compare a predicted trajectory with a physics simulation, then try wind, orbit or thrust. |
| [Disc Deck](disc-deck/) | Play a music folder on a 3D disc player that stands on the desktop. |
| [Cassette](disc-deck/Cassette/) | Play the same folder from a clear 3D cassette. The tape winds from reel to reel, and side B is on the back. |
| [Stereo Stack](disc-deck/StereoStack/) | Play your folders like radio stations on a 3D hi-fi with working tone controls, a live spectrum and a mixtape. |

## Play Letterpress Lane

[Open the bundled game](#try-nautica) and challenge Rowan, the android. The dictionary is included. [Controls and rules](Letterpress%20Lane/README.md#controls-and-rules)

[![Letterpress Lane showing RAT below the first R in RIVER and a four-point preview](docs/showcase/letterpress-lane.png)](Letterpress%20Lane/)

*Click below the first R in RIVER. Press Space to point down, type AT and press Return to play RAT for four points.*

<details>
<summary><strong>Find two cats or design a 12 m launch</strong></summary>

![Pawprint's first board with two cats in separate colored regions, two paw prints lit and four cats still to find](Pawprint/Previews/dark.png)

*In Pawprint, rule out every square that touches a cat, including diagonals. Each row, column and region gets one cat.*

![Tidepool at sunset showing a dotted path from the ramp to a target across the water, with a 12 m range and 3 m peak](docs/tour/tidepool.png)

*Type `land 12 m away at sunset` in Tidepool. The design reaches a predicted peak of 3 m. Launch to compare the model with the impact point.*

</details>

## System stacks

I chose a shared Swift renderer so the built-in apps can use the same menus, type and window controls. The tradeoff is that a slow frame or crash can affect several tools. A [patched labwc compositor](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4/native/windowserver) places separate Linux app windows among them. [Why I built the window manager](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4#why-build-another-window-manager)

The stack from top to bottom. Each layer builds on the ones below it.

| | Layer | What it does | Made with |
| --- | --- | --- | --- |
| **1** | **Standalone apps** | Open in windows of their own, or stand on the desktop like Disc Deck and Cassette. | Swift, with C++ or Rust where an app needs it |
| **2** | **Desktop and built-in apps** | Draw the Dock, menu bar, Finder, Settings and Player. | [Swift](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/Swift), one shared renderer |
| **3** | **Shared rules** | Decide layout, text, math and file rules. Draws nothing, so tests run it directly. | [PacificNativeKit](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/Kit) |
| **4** | **Host services** | Check each request from the desktop before they touch files, network, sound or devices. | [Python modules in nine layers](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/docs/Modules.md#the-host-services-nativehost) |
| **5** | **Windows and graphics** | Place Linux apps between the built-in windows and put the result on screen. | [Patched labwc](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/windowserver), Wayland, EGL and OpenGL ES |
| **6** | **System services** | Run connections, sound, power and disks. | NetworkManager, PipeWire, BlueZ, systemd and UDisks2 |
| **7** | **Arch Linux** | Runs the hardware. | Linux kernel and drivers |

### What the host services cover

In the order of their layers, from the desktop down to isolation. Some features need optional packages.

| Service | What Nautica provides | What runs underneath |
| --- | --- | --- |
| Windows and graphics | Swift desktop, Dock and window placement | Wayland, patched labwc, EGL and OpenGL ES |
| Power | Sleep, shutdown and performance profiles | systemd-logind and power-profiles-daemon |
| Storage | Disk inventory, removable drives and health reports | Linux block devices, util-linux and UDisks2 |
| Bluetooth | Discovery, pairing and connections | BlueZ and the host pairing agent |
| Video and media | Player, recording and optional 3D headphone sound | FFmpeg, wf-recorder and libmysofa |
| Audio | Input and output selection, volume and per-app mixing | A PulseAudio-compatible server, including PipeWire with pipewire-pulse |
| Firewall | Rule review and zone controls | UFW or firewalld |
| Network | Wi-Fi, Ethernet, VPN profiles and traffic by process | Linux networking and NetworkManager |
| App isolation | Separate spaces for apps, with network and file access you allow | Bubblewrap, Linux namespaces and seccomp |

[Explore the implementation and optional packages](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4#system-stacks)

## Build Plist Explorer

Use Nautica OS with Pacific Swift, Python 3, a C++20 compiler, pkg-config, librsvg, libplist, libxml2, nlohmann-json and OpenSSL development files. The build writes to a local directory. The tests use disposable plists.

```sh
python3 -IB desktop-apps/build.py PlistExplorer
python3 -IB desktop-apps/Tests/explorer.py desktop-apps/.build
pacific open "$PWD/desktop-apps/.build/Plist Explorer.app"
```

For [Roller and Pacific Installer](desktop-apps/), add libarchive and run the build script without a target. Other projects have separate dependencies. See the [build notes](BUILDING.md) before starting services or connecting accounts.

## Verification

The tour uses private desktop sessions with sample documents, test providers and simulated network activity. The recovery screens come from virtual machines. See [image credits and sources](NOTICES.md#desktop-tour).

Run `python3 -IB tests/collection.py` to check the source layout, app metadata and local links. Run `bash tests/offline.sh` for the document helpers, sample packages, game rules, system summary, control tests and WebKit bridge checksums. These checks use local tools and temporary files. They don't change the installed apps.

[Back to the tour](#try-nautica) · [App directory](#apps) · [Credits](NOTICES.md)

## Related projects

The [Native desktop](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4) contains Finder and its built-in tools. [Kestrel Mail](https://github.com/chromedome77/kestrel-mail) targets Windows and macOS. Each has its own source and build process.
