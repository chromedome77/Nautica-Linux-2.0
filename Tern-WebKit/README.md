# Tern WebKit 1.1.0 · build 2

Browse full HTTPS pages with JavaScript, then press **⇧⌘R** to read an article without the surrounding site. Press Escape or choose Exit Reader to return to the same document. The normal view uses WebKitGTK 4.1 with its page sandbox. If Nautica cannot start it, Tern explains the permission and offers text-only Reader as a separate choice.

| Action | Where |
| --- | --- |
| Save or remove a bookmark | Star or ⌘D |
| Search bookmarks by title or URL | ⌘B |
| Search recent visits | ⌘Y |
| Request a mobile page for this host | Browse → Use iPhone Safari |
| Restore the default user agent | Click iPhone in the address bar |

History keeps the latest visit to each of up to 500 addresses in the local app profile. Remove one with × or choose Clear History and confirm. Bookmarks, cookies and the Back list in open tabs are separate. The iPhone option changes the WebKit user agent and remembers the exact hostname. Screen size, hardware and available APIs still belong to the desktop.

## Build and check

Install the Nautica Pacific SDK and Swift compiler, Rust 2024 toolchain, GTK 3, libsoup 3, and WebKitGTK 4.1 development files. The tested WebKitGTK package is 2.54.6-1. With a populated Cargo cache or a vendored source directory configured for Cargo, run these commands from this folder.

```sh
bash build.sh
python3 -IB stage.py
cargo test --manifest-path Core/Cargo.toml --release --frozen
bash test.sh
```

The result is `Stage/Tern WebKit.app`. Run the JavaScript check in a private Wayland desktop. With Pacific Pilot installed, run `python3 -IB Tests/reader.py` for the library and Reader flow, `python3 -IB Tests/urls.py` for HTTPS and navigation, and `python3 -IB Tests/native.py /usr/lib/pacific-native` to compare app launches with and without permission to sandbox pages. Those three checks use the network and disposable homes. The Chromium edition is maintained separately.

User 0101 + Codex / Claude. SwiftUI and AppKit window, Rust URL and Reader core, and the PacificWeb interface implemented in C++ on WebKitGTK. The package includes acknowledgements for its Rust dependencies.
