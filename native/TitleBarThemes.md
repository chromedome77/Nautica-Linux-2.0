# Desktop and bar themes

## Desktop Themes

Open **System Settings → Appearance → Themes…**. Choose **Save Current…** or press **S**. Name the look and press Return. Change settings as usual and save another look to build a library. **Replace** updates all five groups after confirmation. **Delete** removes the selected entry and preserves the current appearance.

Select a name with the arrow keys, choose the groups you want and press **Return**. Use the switches or keys **1–5**. **Escape** cancels. **Tab** switches between the desktop library and the existing bar library. Choose **Previous** to reapply the look from before the most recent change in this session.

| Key | Group | Stored choices |
| --- | --- | --- |
| 1 | Colors and fonts | Light or dark mode, accent, interface font, size and weight |
| 2 | Menu and title bars | Bar colors, materials, logo, icons, active title style, controls and spacing |
| 3 | Dock and icons | Dock design and size, desktop icon size and Icon Studio selection |
| 4 | Widgets, Spotlight and Terminal | Widget style including Ink, Spotlight style and Terminal font size |
| 5 | Current wallpaper | The current desktop’s gallery key or solid color |

The accent also colors the Terminal guide and cursor and the optional drag preview. Slate gives the preview a neutral gray. Theme selection leaves the drag setting, accessibility options, startup apps, clock preferences, security, pins, widget positions and other desktops alone. A wallpaper missing from the gallery is skipped. A theme refers to local artwork by key and does not copy image files. Set a different style for just the bars with **Bar Themes**.

### Extending the library

[DesktopTheme](Swift/Settings/DesktopTheme.swift) keeps versioned records in the local `org.pacific.desktop-themes` preference domain. [Preferences](Swift/Core/Preferences.swift) serializes edits on the same queue used by the existing bar library. Updates compare the selected record with the stored value. Unknown record versions or unexpected keys are ignored. The renderer captures only listed visual values. Register new visual settings in the capture and application paths, validate through the preference catalog or a bounded component decoder and add a regression case. Keep shell input, paths, commands and private state out of the format.

Run `python3 -IB native/tests/theme_profiles.py /opt/nautica-linux-2.0` on a GPU host with the updated Fedora installation. This uses a private compositor, validates the socket owner before virtual input and creates a disposable home. It checks saved and partial themes, switching back, missing or invalid records, Ink and protected preferences.

## Bar Themes

Open **System Settings → Menu Bar → Themes…** or **Appearance → Themes… → Bar Themes**. Click **Save Current** to name a snapshot of both bars. Choose a saved theme, Previous, or one of the three built-in looks. The preview combines your current settings with the parts you selected. Choose **Menu Bar**, **Title Bars** or **Both**, then **Apply**. The initial selection follows the pane you opened. Escape leaves the desktop alone. **Previous** holds the last look in this session.

To edit a saved theme, apply it and make your changes. Select it again and use **Replace** to update the selected parts, or **Save Current** for a new copy. Deleting a saved theme leaves the desktop as it is. A theme includes the logo, bar colors, icon choices, spacing, order, visibility, modules, clock format, active window style and title bar actions. Changing themes leaves the Dock, wallpaper, light or dark mode, accessibility and Focus alone.

In **Menu Bar**, drag **Icon spacing** to set the center distance from 24 to 56 points. The bar can tighten the spacing when room is short. **Menu padding** sets the space on each side of text labels. Click a label or icon in the preview, or open **Customize Items** to change an item, including ones that are hidden. Choose a symbol or import a local PNG. Native keeps a copy of new artwork in the same private store as Icon Studio. Older path-based icons still work and fall back to the original symbol or text if a picture is missing.

## Window title bars

In **System Settings → Appearance**, choose Standard, Acrylic, Classic, Graphite, Crystal, Solid or Minimal. The preview shows Finder, Quick Look and a dialog together. The selection applies immediately across the desktop. Standard keeps its original layout. Compact themes have separate control and material settings. Each of the three controls starts with a 28-point-wide target. The default circles are about 19 points across in Minimal and 23 in the other compact themes. With monochrome controls, hover for colors. Use F6, arrow keys and Return for the window controls. Hover over the expansion button for tiling. Alt-click it for zoom or restore.

Drag **Window button size** below Frame color to resize close, minimize and zoom together. The size ranges from 10 to 24 points in compact themes and 10 to 18 in Standard. The preview and Native windows update as you drag. Other windows framed by Nautica update when you release. Smaller circles keep the same click area. Use the reset arrow to restore the current theme’s original size.

With a compact style, **Button spacing** sets the center distance between Close, Minimize and Expand to 24–40 points. **Tool spacing** adjusts app actions to 26–48 points. Under **Title bar actions → Customize**, click a window button or an app tool icon to change its artwork. The three buttons use the standard action marks on hover, keyboard focus or increased contrast. Custom symbols and PNGs are for Native windows. System-decorated windows follow the button spacing and retain the system symbols. Standard uses its original integrated controls.

All seven themes have **Frame color**, **Dark to light**, **Acrylic transparency**, **Active window stroke** and **Blur**. Each theme remembers its own choices. A thin white line follows the active window. Click the sample next to the switch to change the stroke color or switch it off. Click the reset arrow to restore white and turn the stroke back on.

The middle of **Dark to light** keeps the selected color. Drag left toward black or right toward white. **Acrylic transparency** controls how much of the blurred wallpaper shows through. At 0% the frame is opaque. **Blur** adjusts the softness of the wallpaper. Standard uses a light tint over its integrated toolbars to keep app controls readable. Reduce transparency and Increase contrast keep frames opaque. While they override the slider, a row below it names them and offers **Turn Off**. Your transparency value stays saved.

**Frame color** starts at Neutral. In Acrylic, Neutral keeps the wallpaper’s blurred detail in grayscale. Gray keeps the original Acrylic tint. Ocean, Lagoon, Sage, Honey, Rose and Iris follow Light and Dark. The multicolor button opens a picker with RGB, saturation and a six-digit hex field. Apply saves the color. Escape cancels. Resetting a row leaves your other choices intact. **Restore Defaults** resets the current theme.

Under **Title bar actions**, drag to reorder, click to hide or show, or restore the original order for the selected app. Secondary actions move into More as the window narrows. Search opens inside supported title bars. Use **Hide controls when viewing images** to reveal the controls at the top of a photo in Preview or Quick Look. Quick Look sends photo edits to Preview for review before saving.

The Swift renderer samples the desktop behind the frame. In compact themes the Finder and System Settings sidebars blur the windows behind them. The Acrylic transparency and Blur sliders control the effect. File lists and settings pages stay opaque, and the sidebar keeps a tint for legibility. Zero transparency, Reduce transparency and Increase contrast give solid sidebars. External windows with server decorations use the theme’s opaque palette and active border color. Applications with their own integrated title bars and attached sheets retain their controls. In a windowed test session the host controls windows outside the session.

### GTK 3 and GTK 4 on Fedora 45

The optional [Nautica GTK service](../tools/nautica_gtk.py) gives GNOME apps the Nautica login's title color, window controls, spacing and active border. It uses the opaque frame palette for Acrylic. The application still handles dragging, closing, minimizing, maximizing and restoring. Header actions, tabs and menus stay in place. GTK decides which buttons a window offers, their placement and the minimum space its tools need.

After enabling the service or changing the title bar theme, **fully quit and reopen the application**. A new window in an existing process can keep the previous style. The service follows the installed Nautica login under `/opt/nautica-linux-2.0`. Running only the windowed edition on another desktop does not activate it.

Install once as the desktop user from the repository root. This uses Fedora's Python 3, PyGObject and GLib. It does not require an administrator or a renderer rebuild.

```sh
install -Dm755 tools/nautica_gtk.py "$HOME/.local/libexec/nautica_gtk.py"
install -Dm644 tools/nautica-gtk.service "$HOME/.config/systemd/user/nautica-gtk.service"
systemctl --user daemon-reload
systemctl --user enable --now nautica-gtk.service
systemctl --user is-active nautica-gtk.service
```

During the login the service prepends one import to each profile's `gtk-3.0/gtk.css` and `gtk-4.0/gtk.css`. Both the account and Nautica's private home are supported. All apps using those profiles can pick up the style, including apps on another simultaneous desktop. The service watches the login and theme files without polling. It removes its import and generated files at logout or when stopped. It never edits `settings.ini` or global GNOME preferences. Put custom rules in `gtk.css` after the import. Linked configurations and edits to the generated files are protected.

Use the following command to turn it off, then reopen the apps. If a prior service was interrupted, run `"$HOME/.local/libexec/nautica_gtk.py" --remove` after stopping it.

```sh
systemctl --user disable --now nautica-gtk.service
```

The original Graphite helper remains available separately. Avoid enabling both in the same profile. Applications that use a private configuration, ignore GTK CSS or draw their entire frame themselves may look different. Fully isolated guests retain their own outer Nautica frame.

Run `python3 -IB native/tests/test_nautica_gtk.py -v` from the repository root. The installed Fedora tests use disposable profiles, a synthetic login and a headless compositor. To verify interaction, open Boxes and Calculator, switch focus, use F10 and Escape, then minimize, reactivate, maximize and restore each window. Check a dialog with only a close button. After disabling the service, relaunch the apps and confirm their original appearance.

## Dock

**Desktop & Dock** controls position, size, magnification, hiding, indicators and window previews. With magnification enabled, the icon under the pointer grows most. Neighboring icons gradually grow and shrink as you move along the Dock. The divider stays the same width. Reduce Motion and Low Power turn magnification off. With previews enabled, hover over a running app with several windows and click a thumbnail or use arrows and Return. Use **Dock theme** in either pane to match the windows or choose a separate look. Drop a PNG onto the image well, then use the texture, choose one of its colors or request an AI suggestion. AI uses sampled colors and the configured model. Review the preview and click Apply. **Icon Studio** edits app and file icons separately.

Drag a Finder folder to the section with Downloads and Trash. Right-click the folder to set its view, display and sorting. Automatic chooses a fan for a small set with room and a grid otherwise. Scroll for more entries. Removing a folder from the Dock leaves the files alone. Date Added starts with filesystem change time for local files and modification time for shared files. The desktop keeps the ordering timestamp while an item stays in the folder during that session.

## Adding a preset

Add the stable ID, display name, two palettes, material values and preferred controls in Kit/Style/TitleBarTheme.swift. Include the ID in the front service allowlist. FrameThemes.swift exports the catalog to window_lights.py for both the Native atlas and server decorations. Run the Kit checks, then tests/check-frames.sh with a private evidence directory. Use supplied screenshots to compare both scales, idle and hover states, truncation, fallback colors and contrast. Screenshots are design references. They cannot install code.
