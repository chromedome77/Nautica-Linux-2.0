<p align="center"><img src="Assets/Icon.svg" width="80" alt="Citrix Desk"></p>

# Citrix Desk

Find a work app by name or folder and press Return to launch the only match. Citrix Desk runs on Nautica OS. Your separately installed Citrix Workspace for Linux handles authentication, device checks and remote sessions.

**Version 1.2.0, build 2** · User 0101 + Codex / Claude

Open **Citrix Desk** in Applications. To try the source build on a Nautica development system with Pacific Swift, Rust 1.85+ and a C++20 compiler, run these commands in this folder.

```sh
out=$(mktemp -d)
./build.sh "$out"
pacific open "$out/Citrix Desk.app"
```

![Connect to Citrix in light mode with one field for the workspace address or work email](Images/Connect.png)

*Enter a workspace address or choose email setup. You can also open a downloaded ICA file.*

## Connecting

- If a gateway is saved, **Sign in with Firefox** opens it. **Connect in app** sends the address to Citrix Workspace for Linux, which may require a separate store address. **Clear** empties the input so you can enter a different workspace. The Workspace menu also includes the saved gateway.
- This account's optional `~/.config/citrix-desk/gateway` file contains a single HTTPS origin. Delete that file to remove the suggestion. An address is suggested only when it has been configured locally. The app doesn't search session logs.
- Enter the workspace address supplied by IT and choose **Connect**. A bare domain uses HTTPS. Choose **Open in browser** for a web portal.
- For email discovery, choose **Use work email**. Typing a work email also makes this the main action. Enter the email in Citrix Workspace to finish, then choose **Refresh** in Citrix Desk. The launcher does not pass the email as a command argument.
- Choose a workspace to load its catalog. Type a name or folder to filter the list. Click a result to launch it, or press Return when only one result matches.
- Use **Open ICA File** or drag a trusted ICA download into the window. Dropping asks before launch. The system's existing ICA file association stays in place.
- The **Workspace** menu also opens the original client. Use that app to manage accounts and settings.

![Dark mode catalog with Browser, Calculator, Cloud Desktop and Editor under a sample workspace](Images/Catalog.png)

*The test workspace lists apps and desktops together. Search also finds folder names such as Finance.*

## How it works

SwiftUI and AppKit own the interface, URL handling, localized search and sorting. Rust reads Storebrowse records and recognizes email input. C++ runs Storebrowse with explicit argument arrays, a 16 MiB response limit and a deadline. Parsing and sorting run off the UI thread. Citrix Desk declines catalogs above 50,000 unique entries. The three parts link into one executable.

The client looks for the existing installation under `~/ICAClient/linuxx64`, the account launcher at `~/.local/bin/citrix-workspace`, and the system WebKitGTK 4.1 package or its local copy in `~/.local/opt/citrix-webkit-4.1`. The local copy uses Bubblewrap to give Citrix a read-only view of the combined library directories. System libraries stay unchanged. If the system package is installed later, it takes priority.

Citrix Desk calls [Storebrowse](https://docs.citrix.com/us/en/citrix-workspace-app-for-linux/sdk-and-api/storebrowse.html). It never accepts passwords, writes sign-in tokens or reads ICA file contents. The Citrix software manages its own settings and logs. Cancel stops waiting on the command. Any account already added or session already opened remains in Citrix.

## Black screens

A seamless Citrix session can also display an empty remote desktop or a full-screen black Windows Search overlay. `Guard/guard.c` is a small helper that hides these two. It runs as the user service `citrix-black-guard`, sleeps until the Citrix client starts, and hides a window only when it belongs to the client, covers a screen and has one of these names. "Search" must also be black. It never writes window titles to the log.

- Run `Guard/install.sh` to install the optional helper or `Guard/install.sh --remove` to remove it.
- Inspect its actions with `journalctl --user -u citrix-black-guard`.
- `Guard/tests/fake.c` stands in for the client, and `scene.py` runs it on a hidden desktop.

## Development

Run `./test.sh` to compile and check the app in a temporary directory. The tests use local stand-ins for Citrix. No account or vendor software is needed. The build uses the installed Pacific Swift SDK and shell packaging tools, GNU binutils, glibc with pidfd support, Rust 2024 and C++20. It uses no external Rust crates or network downloads. The supplied PNGs were rendered with rsvg-convert from the SVG sources in Assets.

For an interactive test, run `Tests/setup.sh "$HOME"` **inside a fresh Pacific Pilot home** before opening the app. Enter `apps.example.com` for a catalog, `wait.example.com` to try Cancel or `bad.example.com` to see a certificate error. In the catalog, search for Office and press Return. The sample launcher records the selected ID and discovery URL in the test home’s `launched` file.

The optional X11 helper is built separately. Building or opening Citrix Desk does not change its service, the system’s ICA file association or the installed Citrix client.
