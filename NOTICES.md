# Credits and dependencies

Nautica OS apps by User 0101 with Codex and Claude. The individual app credits, original author notices and per-file terms apply. This collection adds no blanket license. The clients for external services are independent projects. Service names and marks belong to their respective owners.

- [Nautica Network](nautica-network/) by User 0101 + Codex uses the Rust [libc crate](nautica-network/Cargo.lock) under MIT or Apache-2.0. The lab calls the system’s iproute2. NetworkManager supplies the reference CLI. Guest tests use wpa_supplicant, the Linux WireGuard driver, libnl and OpenSSL. The optional pre-login guest also uses locally installed Pacific Login, labwc, Xwayland, Mesa, Inter, XKB, curl and nftables. The optional recovery test assembles a private guest from locally installed Linux, BusyBox, systemd, NetworkManager, D-Bus and other host tools and boots it in QEMU. No guest image or upstream executables are distributed here. The screenshots show a virtual Ethernet adapter in a Pacific Pilot session with sample traffic.
- [Disk Map](disk-map/) by User 0101 + Codex uses PacificApp, libc and serde_json. See the [pinned Rust dependencies](disk-map/Cargo.lock).
- [Disc Deck](disc-deck/) by User 0101 + Claude uses GLM by G-Truc Creation. The 3D model is our own work. Its shape follows a real tabletop disc player. It carries no maker’s name, logo or pictures, and has no connection to the maker. The same goes for [Cassette](disc-deck/Cassette/), which follows a real clear cassette, and for [Stereo Stack](disc-deck/StereoStack/), which follows a picture of a vintage stereo.
- [Package Monitor](package-monitor/) uses Arch Linux package metadata, the Arch tracker and CISA KEV. It links to libalpm, libxml2 and SQLite.
- [VM Manager credits](vm-manager/Credits) include the virt-manager project. See [GPL version 2](vm-manager/COPYING) and the individual notices.
- [Tidepool credits](tidepool/Assets/Credits.txt) identify original artwork, Poly Haven assets, PhysX, GLM and the Earth map by Strebe. The map and its projection retain [CC BY-SA 3.0](tidepool/CC-BY-SA-3.0.txt).
- [Letterpress Lane dictionaries](Letterpress%20Lane/Letterpress%20Lane.app/Contents/Resources/Dictionary.md) identify the ENABLE and popular word lists. See [Letterpress Lane art](Letterpress%20Lane/Artwork.md) and [Pawprint art](Pawprint/Artwork.md).
- [Framework7 Icons](sdk/symbols/LICENSE.framework7-icons) supplies the symbols used by the Pacific libraries. [Shoal](shoal/) credits the Fish shell project.
- Web clients require separately supplied WebKitGTK or Chromium Embedded Framework libraries. Citrix Desk requires the vendor's client. Pacific Codex requires a separate Codex installation. No accounts or vendor runtimes are included.

Original project version numbers describe the source snapshots. The collection adapts build paths for a shared checkout, includes the Pacific Film recorder as source, uses a CSS background in its player and points Open Native at the installed session launcher. The standalone utilities use the separate WebKit project for ChatGPT Swift.

## Desktop tour

The tour uses the [Native branch’s artwork and sample files](https://github.com/chromedome77/Nautica-Linux-2.0/tree/native-0.4/docs/showcase), including the Nautica banner, the fictional coastal survey and the Calculator, Pictures, Player, Bluetooth and profile demonstrations. The remaining captures show running software with sample data. Some examples use the companion Pacific desktop and standalone Swift tools. Options and window decorations vary by build.

The Earth photograph in Preview is NASA image ISS064-E-29444, supplied with the COSMIC backgrounds. The Pictures view includes NASA and ESA imagery. The [Native artwork credits](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/artwork/README.md) cover the icon sets. Application artwork and dependencies retain their individual credits above.

The network views use the Native test services and [simulated connections](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/native/tests/network_samples.py). The [Pacific Codex test server](Pacific%20Codex/Tests/fake-codex.py) and [Mara sample report](Mara/Tests/preview.py) supply fictional data. The startup screens show the [workstation rehearsal](https://github.com/chromedome77/Nautica-Linux-2.0/blob/native-0.4/boot/startup/workstation.md) in a virtual machine. No installation media or account data is included.

The [tour site](tour/) and its films were recorded on a private test desktop with an invented account, sample network data and silent stand-in tracks.
