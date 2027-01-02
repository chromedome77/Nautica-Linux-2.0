<p align="center"><img src="App/Resources/AppIcon.png" width="84" alt="Tern app icon"></p>

# Tern 2.1.0 · build 6

Open a private tab with **⇧⌘N**, try a Windows layout in that tab, and keep your usual browsing separate. Tern is a Swift browser for Nautica OS with a Rust core and WebKitGTK.

[Build from source](#build-and-check) · [Extension developer FAQ](Resources/Extensions/Developer%20FAQ.md) · [Example extensions](Resources/Extensions/)

![A regular tab beside a private tab with the Win 11 indicator in Tern’s address bar](Docs/private.png)

*The glasses mark private tabs. Click Win 11 to restore the usual identity.*

## Privacy and site compatibility

| Action | Where |
| --- | --- |
| Open a private tab | Browse → New Private Tab or ⇧⌘N |
| Keep the current mode | Press ⌘T, click + or open a link in a new tab |
| Open a regular tab | Browse → New Regular Tab or ⌘N |
| Start privately | Settings → On Startup → Private tab, or launch with `--private` |
| Use Windows 11 for one tab | Browse → Use Windows 11 in This Tab (Wine), the site lock, or ⇧⌘U |
| Request iPhone Safari for a site | Use the lock in a regular tab with Windows mode off |

Private tabs share an [ephemeral WebKit context](https://webkitgtk.org/reference/webkit2gtk/stable/ctor.WebContext.new_ephemeral.html). Closing the last one ends that session. Private pages stay out of history, recently closed tabs and session restore. They skip regular site permissions, saved blocking exceptions, iPhone preferences and extensions. Built-in tracker blocking follows the global setting. Downloads and bookmarks you choose to keep remain on disk. Sites and your network can still see traffic.

**Windows 11** is off by default. The first time you select it, a headless Wine tool checks the OS build and 64-bit architecture in a disposable prefix. Wait for **Win 11** before browsing. The tool takes no addresses, uses no existing prefix and removes its temporary files. A failed check leaves the tab unchanged. Tern keeps the result in memory for that run.

The tab reloads with a Windows user agent and reports Win32 and [Windows 11 platform hints](https://learn.microsoft.com/en-us/microsoft-edge/web-platform/how-to-detect-win11) through JavaScript. Switching back restores the normal site preference. The setting ends with the tab. WebKit still renders the page. Server-side client hint negotiation, browser-specific features, Windows software and device checks can give different results.

The selected tab flows into the toolbar. Hover over a short tab for its full title and close button. Drag the title to reorder tabs, or use the arrow on the right to find a hidden tab. Roundness and square tabs are in **Settings → Appearance**.

## What it does

| | |
| --- | --- |
| **Privacy** | Trackers and ads from a list in the app are refused before they load, with an exception for a site under the lock. Cross-site tracking prevention, HTTPS only, every page in a sandbox, private tabs, permissions asked once for each site |
| **Search** | Google, DuckDuckGo, Bing, Brave, Startpage, Ecosia or your own. Typing stays on the computer until you press Return |
| **Downloads** | A folder of your choice or a question for each file. Nothing is ever replaced or opened by itself |
| **Extensions** | Made for Tern, in folders that you can read. Three are included: Dark Pages, Quiet Pages, Still Pages |
| **Themes** | Twelve, or any color, light, dark or like the desktop; rounded or square tabs, compact toolbar, new tab background |
| **Languages** | The order that websites see, and spelling |
| **Performance** | WebKit uses all cores; heavy pages may use much more memory on a computer that has it. Unused tabs can sleep, never those with sound or typed text |
| **Careful** | What can’t be undone asks first, with Cancel as the answer to Return. Removed extensions and reset settings are set aside |

Keys: ⌘T, ⌘W, ⇧⌘T tabs · ⇧⌘N private tab · ⌘L address · ⌘F find · ⌘D bookmark · ⌘B bookmarks · ⌘Y history · ⌘J downloads · ⌘, settings · ⇧⌘R reader · ⌘P print.

Tern has no password manager or sync. WebKit doesn’t run Chrome Web Store extensions. Downloads can be stopped but not paused.

## Save or develop extensions

![Tern Extensions settings showing Save Folder and three disabled extensions](Docs/extensions.png)

*Save Folder copies all valid built-in and installed extensions plus the developer FAQ.*

Choose **Settings → Extensions → Save Folder…**. Pick a destination and Tern creates **Tern Extensions**, adding a number if the name is taken. Only declared files and the supported manifest fields are exported. Check code and site lists before sharing. Use **Add from Folder…** to install a copy of a custom extension. **New Extension…** creates a starter. Read the [developer FAQ](Resources/Extensions/Developer%20FAQ.md) for a complete example and the manifest fields.

## On Nautica

Give Tern **Network** and **Page sandbox** in App Permissions for web browsing. Page sandbox is tied to the exact bundle. Recheck it after an update and reopen the app. Choose **Files → Own folder in Downloads** to make exports and downloads visible in Finder under **Downloads → Tern**. Otherwise the app's own Downloads folder can be private.

Your data is in `~/.local/share/local.app.TernWebKit`, as property lists. Tern 1’s `library.json` is read once and stays as it was.

## Map

| Part | File |
| --- | --- |
| Tabs, pages, menus, keys | `App/Tern.swift` |
| Window | `App/BrowserView.swift` |
| Tab shape, icons, hover and drag | `App/TabStrip.swift` |
| Settings, downloads and extensions pages | `App/Pages.swift` |
| Everything that removes, downloads or asks | `App/Care.swift` |
| File picker inside the sandbox | `App/Picker.swift` |
| Settings and extension format | `App/Settings.swift` |
| Export and import | `App/ExtensionFolder.swift` |
| Windows tab identity | `App/Windows.swift`, `Resources/Windows.js`, `Tools/tern-windows` |
| Colors | `App/Theme.swift` |
| Addresses, tab order, reader | `Core/src/lib.rs` |
| WebKit | `webkit.cc`, and `tern.cc` for blocking, extensions, downloads and memory |

## Build and check

Nautica’s Pacific SDK with Swift, Rust 2024, GTK 3, libsoup 3 and WebKitGTK 4.1 (tested with 2.54.6), and a filled Cargo cache. The optional Windows mode requires Wine with `winecfg -v win11` support, tested with Wine 11.23. Allow about 400 MiB of temporary space for its first check. The other features work without Wine.

```sh
bash build.sh
python3 -IB stage.py
python3 -IB Tests/privacy.py
python3 -IB Tests/folder.py
python3 -IB Tests/tabs.py
cargo test --manifest-path Core/Cargo.toml --release --frozen
bash test.sh
```

The result is `Stage/Tern.app`. The offline privacy test exercises the engine, cookies, local storage, private startup and identity changes. The folder test requires Wine and verifies activation, cancellation, repeat export and the files copied in a disposable Nautica home. The offline tab test uses Pacific Pilot and Pillow on a private desktop. It checks the join with the toolbar, narrow square tabs, tab selection, dragging, closing and the new tab button.

For a build from the local app vault, extract the included Rust sources first. Run the commands below in the extracted source folder, then build as above in the same shell.

```sh
tar -xf vendor.tar.zst
export CARGO_HOME="$PWD/.offline-cargo"
mkdir -p "$CARGO_HOME"
printf '[source.crates-io]\nreplace-with="vendored"\n[source.vendored]\ndirectory="%s/vendor"\n[net]\noffline=true\n' "$PWD" > "$CARGO_HOME/config.toml"
```

For a private installation, match the directory permissions of an app vault restore with `find Stage/Tern.app -type d -exec chmod 700 '{}' +` before installing.

`Tests/reader.py`, `urls.py` and `native.py` check the window in a private desktop and use the network.

User 0101 + Codex / Claude. Tracker list and extensions by User 0101 + Claude. WebKitGTK and Wine by their respective contributors. Wine is invoked as an optional system tool. Acknowledgements for the Rust dependencies are in the app.
