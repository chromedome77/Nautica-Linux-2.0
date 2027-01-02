# Desktop and bar themes

## Desktop Themes

Open **System Settings → Appearance → Themes…**. Choose **Save Current…** or press **S**. Name the look and press Return. Change settings as usual and save another look to build a library. **Replace** updates all six groups after confirmation. **Delete** removes the selected entry and preserves the current appearance.

Select a name with the arrow keys, choose the groups you want and press **Return**. Use the switches or keys **1–6**. **Escape** cancels. **Tab** switches between the desktop library and the existing bar library. Choose **Previous** to reapply the look from before the most recent change in this session.

| Key | Group | Stored choices |
| --- | --- | --- |
| 1 | Colors and fonts | Light or dark mode, accent, interface font, size and weight |
| 2 | Menu and title bars | Bar colors, materials, logo, icons, active title style, controls and spacing |
| 3 | Dock and icons | Dock design and size, desktop icon size and Icon Studio selection |
| 4 | Widgets, Spotlight and Terminal | Widget style including Ink, Spotlight style and Terminal font size |
| 5 | Current wallpaper | The current desktop’s gallery key or solid color |
| 6 | Cursor | Pointer style only. Older themes leave it unchanged. |

The accent also colors the Terminal guide and cursor and the optional drag preview. Slate gives the preview a neutral gray. Theme selection leaves the drag setting, accessibility options, startup apps, clock preferences, security, pins, widget positions and other desktops alone. A wallpaper missing from the gallery is skipped. A theme refers to local artwork by key and does not copy image files. Set a different style for just the bars with **Bar Themes**.

### Extending the library

[DesktopTheme](Swift/Settings/DesktopTheme.swift) keeps versioned records in the local `org.pacific.desktop-themes` preference domain. [Preferences](Swift/Core/Preferences.swift) serializes edits on the same queue used by the existing bar library. Updates compare the selected record with the stored value. Unknown record versions or unexpected keys are ignored. The renderer captures only listed visual values. Register new visual settings in the capture and application paths, validate through the preference catalog or a bounded component decoder and add a regression case. Keep shell input, paths, commands and private state out of the format.

Run `python3 -IB native/tests/theme_profiles.py /` on a GPU host with the updated Nautica OS installation. This uses a private compositor, validates the socket owner before virtual input and creates a disposable home. It checks saved and partial themes, switching back, missing or invalid records, Ink and protected preferences.

## Bar Themes

Open **System Settings → Menu Bar → Themes…** or **Appearance → Themes… → Bar Themes**. Click **Save Current** to name a snapshot of both bars. Choose a saved theme, Previous, or one of the three built-in looks. The preview combines your current settings with the parts you selected. Choose **Menu Bar**, **Title Bars** or **Both**, then **Apply**. The initial selection follows the pane you opened. Escape leaves the desktop alone. **Previous** holds the last look in this session.

To edit a saved theme, apply it and make your changes. Select it again and use **Replace** to update the selected parts, or **Save Current** for a new copy. Deleting a saved theme leaves the desktop as it is. A theme includes the logo, bar colors, icon choices, spacing, order, visibility, modules, clock format, active window style and title bar actions. Changing themes leaves the Dock, wallpaper, light or dark mode, accessibility and Focus alone.

In **Menu Bar**, drag **Icon spacing** to set the center distance from 24 to 56 points. The bar can tighten the spacing when room is short. **Menu padding** sets the space on each side of text labels. Click a label or icon in the preview, or open **Customize Items** to change an item, including ones that are hidden. Choose a symbol or import a local PNG. Native keeps a copy of new artwork in the same private store as Icon Studio. Older path-based icons still work and fall back to the original symbol or text if a picture is missing.

## Window title bars

In **System Settings → Appearance**, choose Standard, Acrylic, Classic, Graphite, Crystal, Solid or Minimal. The preview shows Finder, Quick Look and a dialog together. The selection applies immediately across the desktop. Standard keeps its original layout. Compact themes have separate control and material settings. Each of the three controls starts with a 28-point-wide target. The default circles are about 19 points across in Minimal and 23 in the other compact themes. With monochrome controls, hover for colors. Use F6, arrow keys and Return for the window controls. Hover over the expansion button for tiling. Alt-click it for zoom or restore.

Drag **Window button size** below Frame color to resize close, minimize and zoom together. The size ranges from 10 to 24 points in compact themes and 10 to 18 in Standard. The preview and Native windows update as you drag. Other windows framed by Nautica update when you release. Smaller circles keep the same click area. Use the reset arrow to restore the current theme’s original size.

With a compact style, **Button spacing** sets the center distance between Close, Minimize and Expand to 24–40 points. **Tool spacing** adjusts app actions to 26–48 points. Under **Title bar actions → Customize**, click a window button or an app tool icon to change its artwork. The three buttons use the standard action marks on hover, keyboard focus or increased contrast. Custom symbols and PNGs are for Native windows. System-decorated windows follow the button spacing and retain the system symbols. Standard uses its original integrated controls.

All seven themes have **Frame color**, **Dark to light**, **Acrylic transparency**, **Active window stroke** and **Blur**. Each theme remembers its own choices. Light mode uses the shadow to separate windows. Dark mode and Increase Contrast add a thin white stroke to the active window. Use the switch to override that default or click the sample to choose a color. The reset arrow restores the default for the current appearance.

The middle of **Dark to light** keeps the selected color. Drag left toward black or right toward white. **Acrylic transparency** controls how much of the blurred wallpaper shows through. At 0% the frame is opaque. **Blur** adjusts the softness of the wallpaper. Standard uses a light tint over its integrated toolbars to keep app controls readable. Reduce transparency and Increase contrast keep frames opaque. While they override the slider, a row below it names them and offers **Turn Off**. Your transparency value stays saved.

**Frame color** starts at Neutral. In Acrylic, Neutral keeps the wallpaper’s blurred detail in grayscale. Gray keeps the original Acrylic tint. Ocean, Lagoon, Sage, Honey, Rose and Iris follow Light and Dark. The multicolor button opens a picker with RGB, saturation and a six-digit hex field. Apply saves the color. Escape cancels. Resetting a row leaves your other choices intact. **Restore Defaults** resets the current theme.

Under **Title bar actions**, drag to reorder, click to hide or show, or restore the original order for the selected app. Secondary actions move into More as the window narrows. Search opens inside supported title bars. Use **Hide controls when viewing images** to reveal the controls at the top of a photo in Preview or Quick Look. Quick Look sends photo edits to Preview for review before saving.

The Swift renderer samples the desktop behind the frame. In compact themes the Finder and System Settings sidebars blur the windows behind them. The Acrylic transparency and Blur sliders control the effect. File lists and settings pages stay opaque, and the sidebar keeps a tint for legibility. Zero transparency, Reduce transparency and Increase contrast give solid sidebars. External windows with server decorations use the theme’s opaque palette and a one-point border. The active stroke follows the selected color. The invisible resize area extends past the edge. Applications with their own integrated title bars and attached sheets retain their controls. In a windowed test session the host controls windows outside the session.

### GTK 3 and GTK 4 on Nautica OS

The optional [Nautica GTK service](../tools/nautica_gtk.py) matches GTK header bars to the login's colors, artwork, spacing and active border. Acrylic uses its opaque palette. Each application keeps its own controls, menus, tabs, actions and minimum sizes. **Quit and reopen apps** after changing the theme, starting the service or stopping it. New windows in an existing process can keep the old style.

The package leaves the service off. It requires Python 3, PyGObject and GLib. To try it for one session, run `/usr/lib/pacific-native/nautica_gtk.py --follow` as the desktop user and press Ctrl+C to stop. Use one helper at a time. Remove the optional fixed Graphite style with `/usr/lib/pacific-native/client_frames.py --remove` first if enabled.

To follow the installed Native login automatically, run these commands as the desktop user.

```sh
systemctl --user enable --now /usr/lib/pacific-native/nautica-gtk.service
systemctl --user is-active nautica-gtk.service
```

The service watches the Native seat and theme files without polling. During a Native login it prepends one import to each of `~/.config/gtk-3.0/gtk.css` and `~/.config/gtk-4.0/gtk.css`. Personal rules follow the import. All GTK apps sharing that configuration can see it, including those in a simultaneous session. The service leaves private guest profiles, linked configurations, edited generated files, `settings.ini` and global GNOME preferences alone. A windowed Native instance cannot activate the theme. Apps with custom frames or private configurations may look different.

Logout or stopping the service removes the generated files and imports. Disable automatic startup with the following command. After an interrupted shutdown, run `/usr/lib/pacific-native/nautica_gtk.py --remove` with the service stopped.

```sh
systemctl --user disable --now nautica-gtk.service
```

Run `python3 -IB native/tests/test_nautica_gtk.py -v` from the repository root. The installed checks use disposable profiles, a synthetic login and a headless compositor. For an interaction check, switch focus between GTK 3 and GTK 4 windows. Test F10 and Escape, minimize, reactivate, maximize, restore and a close-only dialog. Stop the service, relaunch the apps and confirm their original appearance.

## Dock

**Desktop & Dock** controls position, size, magnification, hiding, indicators and window previews. With magnification enabled, the icon under the pointer grows most. Neighboring icons gradually grow and shrink as you move along the Dock. The divider stays the same width. Reduce Motion and Low Power turn magnification off. With previews enabled, hover over a running app with several windows and click a thumbnail or use arrows and Return. Use **Dock theme** in either pane to match the windows or choose a separate look. Drop a PNG onto the image well, then use the texture, choose one of its colors or request an AI suggestion. AI uses sampled colors and the configured model. Review the preview and click Apply. **Icon Studio** edits app and file icons separately.

Right-click an app, a folder or the Dock divider to see the Dock theme on the menu and its submenus. Custom menus use the Dock tint and opacity, leaving image textures on the Dock itself. Finder menus use the window theme. Choose **Match Windows** to give both the same style. On a transparent background, menus adjust the wallpaper brightness where needed to keep text and keyboard shortcuts readable.

Drag a Finder folder to the section with Downloads and Trash. Right-click the folder to set its view, display and sorting. Automatic chooses a fan for a small set with room and a grid otherwise. Scroll for more entries. Removing a folder from the Dock leaves the files alone. Date Added starts with filesystem change time for local files and modification time for shared files. The desktop keeps the ordering timestamp while an item stays in the folder during that session.

## Adding a preset

Add the stable ID, display name, two palettes, material values and preferred controls in Kit/Style/TitleBarTheme.swift. Include the ID in the front service allowlist. FrameThemes.swift exports the catalog to window_lights.py for both the Native atlas and server decorations. Run the Kit checks, then tests/check-frames.sh with a private evidence directory. Use supplied screenshots to compare both scales, idle and hover states, truncation, fallback colors and contrast. Screenshots are design references. They cannot install code.
