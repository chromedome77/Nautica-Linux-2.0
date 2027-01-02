# Building from source

Start on a Nautica OS development system. Use the installed Pacific SDK and the compiler appropriate to the project. Keep output in a disposable build directory. Source checkouts contain app code and selected shared components. Toolchains, package caches, optional service accounts and installers remain separate.

## Native desktop

[Build the Native package](docs/Native-install.md#source-installation) from `native/`. Check the installed package with `pacman -Qkk pacific-native` and `pacific-native-check`. Follow the [trial staging and rollback instructions](boot/README.md) for the separate `/nautica/System` tree.

## Naut package manager

Run `python3 -IB Naut/build.py /path/to/empty-stage` to stage the system tree. See [installation and compatibility links](Naut/README.md).

## Ready to open

Letterpress Lane, Pawprint, Tidefetch, Open Native and Pacific Film use PacificKit. From the repository root, `pacific build "Letterpress Lane/Letterpress Lane.app" --json` validates one of these source bundles. Run it with `pacific open "$PWD/Letterpress Lane/Letterpress Lane.app"`. Open Native requires the system Native launcher. Pacific Film uses Pacific Pilot, Wayland protocols and FFmpeg development files. Build its recorder with `bash "Pacific Film/build.sh"` before opening it. Use a private test session for recordings.

## Network experiment

**Highly Experimental** · [Nautica Network](nautica-network/README.md#try-it) builds a Rust daemon with a DNS stub, nmcli, nm-online and resolvectl. The demo needs iproute2 and unprivileged user and network namespaces. The [offline VM checks](nautica-network/README.md#rehearse-recovery) use KVM, QEMU and guest helpers compiled with the system headers. Keep the binaries inside the build directory.

## Swift apps

- [Disk Map](disk-map/) builds the Swift window and Rust CLI together. Run `disk-map/build "$(mktemp -d)"` with the locked crates available offline.
- [Disc Deck](disc-deck/), [Cassette](disc-deck/Cassette/) and [Stereo Stack](disc-deck/StereoStack/) are built together. They need libepoxy, cairo, GTK 3, gtk-layer-shell, PulseAudio client headers, librsvg and the pinned GLM that [Tidepool](tidepool/) also uses. Run `disc-deck/build OUT GLM`, then `python3 disc-deck/Tests/check.py OUT`.
- [Package Monitor](package-monitor/) uses Swift, Rust, SQLite and C++ with libalpm and libxml2. Its build script uses locked offline dependencies.

- [Plist Explorer, Roller and Pacific Installer](desktop-apps/) use [PacificApp](sdk/PacificApp/) with a C++ property list helper and Rust archive and installer workers. Check individual developer packages in the project notes.
- [Archive, Legacy App Removal, Passwords and Keys Swift and Claude Swift](utilities/) share a builder. From the root, run `python3 -IB utilities/build.py Archive` for a single target. The others are `Review`, `Passwords` and `Claude`. Keep local inventory reports out of the source tree.
- For [ChatGPT Swift](chatgpt-swift/), install the WebKitGTK 4.1 development headers and libraries. In the app directory, run `bash Engine/build.sh` followed by `python3 -IB build.py Engine/.build/libpacificweb.so .build`. Start with a new output directory.
- [GitHub Manager](github-manager/), [PacificBench](benchmark/), [Shoal](shoal/) and [VM Manager](vm-manager/) resolve the shared PacificApp package by relative path. Keep the checkout together. Shoal needs its matching Fish source and vendored Cargo packages. VM Manager needs a prepared QEMU runtime and a package cache.
- [Citrix Desk](Citrix%20Desk/) links Swift, Rust and C++ into one executable. Run `./build.sh "$out"` in its folder with a fresh output directory. Tests use a sample client. A real session requires Citrix Workspace for Linux.
- [Pacific Codex](Pacific%20Codex/), [Tern](Tern/) and [Tern WebKit](Tern-WebKit/) have separate build and test scripts. Supply the development libraries listed in each project.
- Mara's Swift app is in `Mara/App`. The staging helper takes the directory containing the converted bundle. The background service, optional local model and mail configuration are independent of the window. Review the service settings before enabling them.
- [Adaptive Engine](adaptive/) and Pacific Browser need the full Swift compiler including its static libraries. Set `PACIFIC_SWIFT` to its usr directory. For Browser, install the CEF headers, wrapper sources, libraries, GTK 3, Wayland protocols, SQLite and libsecret. Run `python3 -IB browser/build.py /path/to/empty-output`. The build uses PacificKit styles from the installed shell. Set `PACIFIC_KIT` to the directory containing pacifickit to override it.
- [Tidepool](tidepool/) uses a separate dependency stage. Follow its instructions for PhysX, GLM, textures and graphics support.

Some window integration tests also need a complete Desktop development tree, Pacific Pilot or a built Native checkout. Source bundle validation and helper tests cover a smaller scope than a full desktop test.
