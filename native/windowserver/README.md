# Pacific-Native's window server

labwc 0.20.3 (GPL-2.0-only) with `panes.patch`, `frames.patch`, `file-drag.patch`, `app-clipboard.patch` and `sealed.patch`. All of Native is one full-screen surface. The patch shows that surface again, clipped to each window, among the windows of other programs. So all windows share one order: the wallpaper stays below, the Dock, menu bar and menus above.

- `build.sh [TARBALL]` checks the source's sum, applies all five patches, adds the three C files and writes `labwc` here.
- `Swift/Windows/Panes.swift` says where the windows are, `front_service.py` checks it and writes it into the pipe `$PACIFIC_PANES`, `src/panes.c` arranges them. `include/panes.h` describes the lines.
- The line `list` in the same pipe asks where all windows are, front first. The answer is the file `$PACIFIC_PANES-list`; screenshots use it to find the window under the pointer.
- `session.py` uses this copy when it runs, and the computer's own labwc when it does not or has crashed.
- wlroots marks a surface as hidden as soon as one of the nodes that show it is. `panes_keep_drawing` corrects that; without it Native freezes after a window was minimized.


## Acrylic sidebars

Run `python3 -IB native/tests/frames.py /path/to/extracted-package /path/to/evidence --sidebars` to check Finder and System Settings against the wallpaper and an overlapping window. The test compares empty sidebar margins at 0% and 100% transparency on private seats.

## Focus and stacking

Swift owns the order of Native windows and their keyboard target. The compositor owns the order between Native panes and other clients. Focusing a window raises it, including a sibling selected after a close or minimize. An explicit selection in Overview requests a raise even when that pane was the last Native one used. Floating notes remain above the key window.

Show Desktop keeps the Swift cover above the workspace. Its own layout flag hides the workspace on the other outputs too. A focus change, the next normal layout or loss of the Native surface reveals the workspace again. The compositor keeps the scene order and minimization states intact. Overview and screenshot selection leave other outputs visible.

The Swift sender reserves space for the front windows first. Each message fits in 3900 bytes and carries up to 80 windows, 24 clips per window and 160 clips in total. The server rejects oversized updates as a unit. If a layout cannot fit, windows at the back lose their independent clips first.

The login compositor handles ⌘W for independent clients with a normal close request. Native retains its own document and tab shortcuts. A transient without an app ID shares its parent's Dock identity while keeping its own close target. Labwc decides which children are modal.

Run `python3 -IB native/tests/frames.py /path/to/extracted-package /path/to/evidence --stacking` for mixed stacking, Hide, Overview and Stage Manager checks in private seats.

Use `--integration` for modal children, layout limits and editing shortcuts, or `--monitors` for a 1× and 2× pair of virtual displays. Add `--gpu` to exercise Vulkan on a private seat with a render node.

## Full screen of other programs

A full-screen window of another program ends below the menu bar and beside a slim Dock, on the output where Native is. So the system menu, both lower hot corners and the window's own menu stay in reach. Swift owns the sizes: `Pane.keeping` puts them into the flags of every layout, `panes_inset_fullscreen` in `panes.c` takes them off the box. `outsideFull` in `FullScreen.swift` decides when the Dock is slim. Another output has no menu bar, so a window there still covers all of it. The stock labwc fallback covers everything too.

Run `python3 -IB native/tests/frames.py /path/to/extracted-package /path/to/evidence --covering` for both Dock directions.

## Live cursor changes

Native previews the choice immediately and sends the final style after release. The seat service switches its managed Pacific link and writes a single `cursor` line to the panes pipe. The server reloads just the pointer artwork. Re-entering a focused surface while a button is held can lose the release and subsequent clicks. The server therefore also defers any cursor reload that collides with a new press until the last button is up. The stock fallback has no panes pipe and reads the link at its next reload.

Run `python3 -IB native/tests/frames.py /path/to/extracted-package /path/to/evidence --pointer` for held clicks, a late refresh, style menus and interaction with a second app.

## Shared title bars

Both seat configurations request Nautica frames for normal windows. The window server negotiates that choice with Wayland clients even when they prefer a custom frame. Firefox receives MOZ_GTK_TITLEBAR_DECORATION=none at launch to keep its tabs and toolbar without duplicate controls. Later rules preserve Native surfaces and compatibility containers.

`FrameThemes.swift` reads the compact title bar layout, palette and hit targets from PacificNativeKit. At build time `window_lights.py` draws the same controls for Native’s texture atlas and the window server’s SVGs. The installed themes live under `/usr/lib/pacific-native/share/themes/PacificNative*/labwc`. In a login, `Swift/Windows/Front.swift` sends changes to appearance, contrast and double-click timing. `front_service.py` validates the values, updates only the seat’s private configuration and reloads its own compositor. No timer or per-window capture is needed.

`frames.patch` keeps the three hover symbols together across focus changes, leaves space between the controls and a long title, and checks pointer distance before interpreting two clicks as a double-click. An `otherbind` applies only while another program than Native is in front, and one without modifiers not over a full-screen window: ⌘H, ⌥⌘H, ⌘Q, F3 and F11 reach Native through front_service.py that way, and Native keeps handling them itself when it has the keyboard. A `framebind` applies only to the active window with a server title bar, including while the bar is hidden in full screen. The stock labwc fallback ignores those bindings and uses its own single-button hover behavior. Both servers use the same theme and mouse bindings.

### Run from the checkout root

- `native/tests/check-frames.sh` compiles the relevant Kit files in a temporary directory and checks frame settings, targets, assets and service boundaries. It needs the Swift toolchain and Python with Cairo.
- `native/tests/check-frames.sh "$PWD/Packages/frame-review"` also builds the patched server in a temporary directory and runs it headless with a fresh home and private display. Use an unused output directory for the screenshots and log. Set `LABWC_SOURCE` to the pinned tarball when it is outside the default checkout. The graphical test uses Pacific Pilot, foot, wlr-randr, grim, Pillow, NumPy and PySide6.
- `python3 -IB native/tests/frames.py /path/to/extracted-package "$PWD/Packages/frame-review"` exercises the packaged server and artwork directly. It checks dark, light and high contrast, active and inactive controls, fast zoom and restore, drag, border resize, tiling, minimize, full screen, client decorations and a Qt editor cancelling Close at 2× scale.

## Finder drag and drop

The outer compositor knows which app is under the pointer. Only the inner compositor has the parent surface and the serial of the original press. On a threshold crossing, Finder writes the press time and volume-relative selection to `/run/pacific/request`. The inner compositor starts a copy-only Wayland drag for that press. It routes motions and releases over Native back to Finder. The outer compositor handles Escape during the pointer grab.

`file_transfer.py` resolves names on the host through the same personal-folder and sharing checks as the file panel. The broker accepts names through `/run/clipboard/drag` and returns URI lists or read-only document portal keys. The drag never takes over the clipboard. Chromium requests all representations before deciding whether to accept a drop, so a hover receives the URI list and an empty response for the portal key. A sandboxed target must request the portal representation after drop. One request fits in an atomic 4096-byte write. Larger drags remain local.

The other way, a drag of another program over Native: the inner compositor is the `wl_data_device` of the seat. It writes `over N` and the types to `/run/pacific/visit`, relays the motions as pointer motions, and after a drop writes `drop N` and collects the data in a thread into `visit-N/` (`name`, `files`, `uris`, `text`, `data`; at most 64 MB and 20 seconds; the folder gets its final name last). The pointer has left Native before the drop is told, so Swift/Files/Arrivals.swift keeps the last place. File addresses go through `file_transfer.py`, which only names files that Native may see. Measured: Chromium offers the original file as `application/octet-stream;name=…`, Firefox converts to `image/png` and offers empty `image/jpg` and `image/gif`, and tells a link only as text.

When the patched compositor is unavailable, the system compositor still supports local Finder moves, the chooser and clipboard. Use the patched server on both sides to test cross-window drags and cancellation.

## Isolated application clipboard

The per-app compositor accepts two launch modes from app_sandbox. Copy out only discards incoming offers before they can become a selection. Copy and paste enables both directions. With neither mode the app keeps its private clipboard. The parent sends its ordinary data device offers to the surface holding keyboard focus. The nested compositor recognizes its own output surface, withdraws parent offers on leave and uses the parent input serial for copies in the other direction. This avoids trusting a window title or an app-supplied focus claim. Data moves on demand through bounded private pipes. The compositor does not pass client descriptors between displays. This path leaves the Finder drag compositor, the login compositor and isolated terminal sessions unchanged.

## Sealed windows

A browser in Isolated or Network mode has its windows on the desktop, not in a compositor of its own. `app_sandbox.napp` asks for a connection through the [security context protocol](https://wayland.app/protocols/security-context-v1) with the engine `local.pacific.Sealed`. The app inside sees that connection only, and labwc already keeps the privileged protocols from it: no pictures of the screen, no virtual keyboard, no list of windows, no clipboard manager. `src/sealed.c` adds what the private compositor did:

- The window is always called what the launch service called it, whatever the app says. So the Dock and the permission list show the right app. No other app in walls can call itself Native or labwc.
- Only with **Copy and paste** and keyboard focus does it get the text, HTML and PNG pictures of what others copied, and nothing of a copy with a password or names of files. With **Clipboard** off it gets nothing. The whole clipboard comes back for the next app.
- It can copy only while it has the keyboard, and only with **Copy out only** or **Copy and paste**. Others get the same few types from it. Chromium and Firefox paste their own copies with everything in them.
- Nothing of other apps can be dragged into it, as every window on the way could read it. Names of files are taken out of what is dragged from it.
- Text that is only selected stays in its app.

The server sets `PACIFIC_SEALED` to its display name. Without it, as with the computer's own labwc or a server from before an update, the launch service uses the private compositor. A connection that can't be made ends the launch. It never falls back to the ordinary display.

Run `python3 -IB native/tests/sealed_windows.py /path/to/labwc` for these rules on a private headless display. It needs python-pywayland.
