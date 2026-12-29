# Citrix Desk

Citrix Desk is a local SwiftUI front end for the existing Citrix Workspace for Linux installation on Pacific. The window and catalog run in Swift. Citrix handles authentication, device checks and remote sessions.

## Connecting

- If a gateway is saved, **Sign in with Firefox** opens it. **Connect in app** sends the address to Citrix Workspace for Linux, which may require a separate store address. **Clear** empties the input so you can enter a different workspace. The Workspace menu also includes the saved gateway.
- This account's optional `~/.config/citrix-desk/gateway` file contains a single HTTPS origin. Delete that file to remove the suggestion. An address is suggested only when it has been configured locally. The app doesn't search session logs.
- Enter the workspace address supplied by IT and choose **Connect**. A bare domain uses HTTPS. Choose **Open in browser** for a web portal.
- For email discovery, choose **Use work email**, finish in Citrix Workspace, then choose **Refresh** in Citrix Desk.
- Choose a workspace to load its catalog. Type a name or folder to filter the list. Click a result to launch it, or press Return when only one result matches.
- Use **Open ICA File** or drag a trusted ICA download into the window. Dropping asks before launch. The system's existing ICA file association stays in place.
- The **Workspace** menu also opens the original client. Use that app to manage accounts and settings.

## How it works

The client looks for the existing installation under `~/ICAClient/linuxx64`, the account launcher at `~/.local/bin/citrix-workspace`, and the system WebKitGTK 4.1 package or its local copy in `~/.local/opt/citrix-webkit-4.1`. The local copy uses Bubblewrap to give Citrix a read-only view of the combined library directories. System libraries stay unchanged. If the system package is installed later, it takes priority.

Citrix Desk calls [Storebrowse](https://docs.citrix.com/us/en/citrix-workspace-app-for-linux/sdk-and-api/storebrowse.html) with argument arrays. It never accepts passwords, writes sign-in tokens or reads ICA file contents. The Citrix software manages its own settings and logs. Cancel stops waiting on the command. Any account already added or session already opened remains in Citrix.

## Black screens

When Citrix shows its programs as separate windows, the server also sends two that were never meant to be seen: Windows' "Search" overlay, which the client paints black over the whole screen, and the server's empty desktop. `Guard/guard.c` is a small helper that hides these two. It runs as the user service `citrix-black-guard`, sleeps until the Citrix client starts, and hides a window only when it belongs to the client, covers a screen and has one of these names; "Search" must also be black. It never writes window titles to the log.

- Install or update: `Guard/install.sh`. Remove: `Guard/install.sh --remove`.
- What it did: `journalctl --user -u citrix-black-guard`.
- Test: `Guard/tests/fake.c` stands in for the client, and `scene.py` runs it on a hidden desktop.

## Development

Run `./test.sh` from a Pacific desktop terminal to build the app and run the Swift checks with temporary sample programs. Run `pacific convert .` to package and install it. The Swift SDK and Pacific installation supply SwiftUI, AppKit and the application runtime. The PNG assets in Assets were rendered with rsvg-convert from the SVG sources.

Tests/setup.sh is a fixture installer for a temporary Pacific Pilot home only. It supplies simulated workspaces and session commands for UI testing without an account.
