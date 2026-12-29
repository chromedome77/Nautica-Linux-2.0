# Tern 1.1.0 · build 2

User 0101 + Codex

Tern is a standalone browser for Nautica OS. The window, tabs, toolbar, start page and reader use Pacific SwiftUI. The address field and PacificWeb surface use AppKit bridges. A local Rust library owns URL handling, tab order and selection, and up to twelve recently closed page addresses in memory. The original Tern icon, bundle ID, profile and default browser choices stay in place.

## Using Tern

Type a host for HTTPS or words for a search. Begin with ? to search literally. Searches leave the computer only when submitted. Command-L selects the address, Command-T opens a tab and Command-W closes it. Command-Shift-T reopens the last closed page in a new tab without restoring form contents. Command-R reloads or stops. Command-[ and Command-] move through history. Control-Tab cycles tabs. Use the three dots for the Browse menu and About Tern.

Nautica Native launches local apps offline by default. **Settings → General → Applications → Tern → Network** allows network access, including the local network, while keeping personal files separate. Quit Tern before a change and open it again afterwards. The app never changes this setting.

- **Reader mode** is used when Native prevents Chromium from creating its own sandbox. It opens public HTTPS text and links using a separate Rust helper and DuckDuckGo HTML search. It does not execute scripts or load styles, images, forms or cookies. Some sites need a full browser. Large documents are shortened. Each request is limited to 2 MiB and five redirects, and each destination must pass the HTTPS policy. A closed tab or replacement navigation cancels the helper. Set TERN_READER_ONLY=1 for the same behavior on Hybrid.
- **Full browsing** uses sandboxed Chromium through PacificWeb when renderer isolation is available, including on Hybrid. It uses Google Search and a separate Tern profile that stores site data between launches. Clicked HTTPS pop-ups open separately. Automatic pop-ups, file transfers, camera, microphone, location and certificate exceptions are blocked. Some sign-in flows require a connected pop-up.

## Build and verification

Use the sibling web and sdk directories, Pacific Swift, a Rust 2024 toolchain, the installed CEF package and sources, GTK 3, Wayland, EGL and GLES development files. The first build needs Cargo registry access. Cargo.lock fixes dependency versions. Run in this directory.

```sh
python3 build-engine.py
python3 stage.py
bash test.sh
python3 -IB Tests/desktop.py
python3 -IB Tests/reader.py
```

The engine build applies the Nautica software frame fix to a private copy when the installed sources need it. The stage script runs pacific convert, installs the private renderer client, Rust components and acknowledgements, and checks linkage. A plain conversion omits required files. Test against the staged bundle before installing with `pacific install Stage/Tern.app`.

The desktop checks use disposable Pacific Pilot homes and public pages with no sign-in. They require Pilot, psutil, user namespaces and network access. In a private Wayland desktop run `python3 -IB Tests/native.py Stage/Tern.app` to inspect the actual Native Network guest in .build/native.png. Use Tests/launch.py with a fresh Pilot home for the direct launcher check. Tests accept the installed bundle as a path argument. They do not change live permissions.
