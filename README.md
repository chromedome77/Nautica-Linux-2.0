<p align="center">
  <img src="desktop-apps/PlistExplorer/Icon.svg" alt="" width="68">
  <img src="desktop-apps/Roller/Icon.svg" alt="" width="68">
  <img src="desktop-apps/Installer/Icon.svg" alt="" width="68">
</p>

# Nautica Linux 2.0

Browse a property list, unpack a single file from a ZIP, or check what a package will install. Explore [26 standalone Nautica OS apps](Apps/) and their source code.

**Try [Pawprint](Pawprint/) on Nautica OS** from the top of this checkout. The puzzle runs offline and needs no compilation.

```sh
pacific open "$PWD/Pawprint/Pawprint.app"
```

[Apps](#apps) · [Native desktop](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4) · [Build Plist Explorer](#build-plist-explorer) · [Run the checks](#verification) · [Credits](NOTICES.md)

<a name="app-directory"></a>

## Apps

**[Open the Apps catalog](Apps/)** for a quick tour and links to every project. The [built-in apps](Apps/README.md#built-in-apps) include Player, Finder and Calculator.

[Files and utilities](#files-and-utilities) · [Internet and communication](#internet-and-communication) · [Development and system tools](#development-and-system-tools) · [Games and experiments](#games-and-experiments)

![Plist Explorer with an expanded dictionary of sample Finder settings and a Favorites array](docs/showcase/plist-explorer.png)

*Plist Explorer keeps keys, types and values side by side. Expand an array to inspect its children.*

### Files and utilities

| App | What you can do |
| --- | --- |
| [Plist Explorer](desktop-apps/PlistExplorer/) | Edit typed values and convert between XML and binary property lists. |
| [Roller](desktop-apps/Roller/) | Test an archive and extract selected entries into a new folder. |
| [Pacific Installer](desktop-apps/Installer/) | Inspect Debian, RPM or Arch packages before making a Pacific package. |
| [Archive](utilities/Archive/) | Browse and unpack archives with the standalone Swift utility. |
| [Legacy App Removal](utilities/Review/) | Review package use and preview a removal plan. |
| [Passwords and Keys Swift](utilities/Passwords/) | Inspect keyring labels and manage entries created by this app. |
| [Shoal](shoal/) | Open a terminal and work with a Fish shell. |

### Internet and communication

| App | What you can do |
| --- | --- |
| [Pacific Browser](browser/) | Browse with the Swift desktop browser and Chromium engine. |
| [Tern](Tern/) | Browse with Chromium or open a simplified reading view. |
| [Tern WebKit](Tern-WebKit/) | Browse JavaScript sites, switch to Reader, search bookmarks and history, or request iPhone Safari by site. |
| [ChatGPT Swift](chatgpt-swift/) | Open ChatGPT in a dedicated WebKit window. |
| [Claude Swift](utilities/Claude/) | Use Claude in a separate PacificWeb window. |
| [Citrix Desk](Citrix%20Desk/) | Launch a remote workspace using a separately installed client. |
| [Mara](Mara/) | Review local health reports and configure optional notifications. |

### Development and system tools

| App | What you can do |
| --- | --- |
| [GitHub Manager](github-manager/) | Review diffs, stage files and commit work. |
| [Pacific Codex](Pacific%20Codex/) | Use a local Codex app server from a Swift window. |
| [Nautica VM Manager](vm-manager/) | Inspect hardware and manage local virtual machines. |
| [Package Monitor](package-monitor/) | Inspect signatures, CVEs, runtime needs, rebuilds and removal candidates. |
| [Adaptive Engine](adaptive/) | Inspect how the desktop responds to resource pressure. |
| [PacificBench](benchmark/) | Compare benchmark runs or measure sustained load. |
| [Tidefetch](Tidefetch/) | Check the desktop, graphics hardware and system summary. |
| [Open Native](Open%20Native/) | Open the installed Native desktop in a separate window. |
| [Pacific Film](Pacific%20Film/) | Record a scripted tour on a private test desktop. |

### Games and experiments

| App | What you can do |
| --- | --- |
| [Pawprint](Pawprint/) | Place one cat in each row, column and color region. |
| [Letterpress Lane](Letterpress%20Lane/) | Play a word game against a computer opponent. |
| [Tidepool](tidepool/) | Try physics experiments in a 3D scene. |

![Pawprint showing two cats placed on a six-by-six puzzle board in dark mode](Pawprint/Previews/dark.png)

*Pawprint starts with two cats in place. Find four more without letting them touch.*

![Nautica VM Manager displaying the CPU, memory and offline network settings for a sample guest](vm-manager/Images/Compact.png)

*VM Manager shows the resources assigned to a guest before it starts.*

## Build Plist Explorer

Use Nautica OS with Pacific Swift, Python 3, a C++20 compiler, pkg-config, librsvg, libplist, libxml2, nlohmann-json and OpenSSL development files. The build writes to a local directory. The tests use disposable plists.

```sh
python3 -IB desktop-apps/build.py PlistExplorer
python3 -IB desktop-apps/Tests/explorer.py desktop-apps/.build
pacific open "$PWD/desktop-apps/.build/Plist Explorer.app"
```

For [Roller and Pacific Installer](desktop-apps/), add libarchive and run the build script without a target. Other projects have separate dependencies. See the [build notes](BUILDING.md) before starting services or connecting accounts.

## Verification

Run `python3 -IB tests/collection.py` to check the source layout, app metadata and local links. Run `bash tests/offline.sh` for the document helpers, sample packages, game rules, system summary, control tests and WebKit bridge checksums. These checks use local tools and temporary files. They don't change the installed apps.

## Related projects

The [Native desktop](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4) contains Finder and its built-in tools. [DRAW](https://github.com/chromedome77/DRAW) is a browser-based vector editor. [Kestrel Mail](https://github.com/chromedome77/kestrel-mail) targets Windows and macOS. Each has its own source and build process.
