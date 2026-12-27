# Title bar themes and the Dock

In **System Settings → Appearance**, choose Standard, Acrylic, Classic, Graphite, Crystal, Solid or Minimal. The preview shows Finder, Quick Look and a dialog together. The selection applies immediately across the desktop. Standard keeps its original layout. Compact themes have separate control and material settings. Each of the three controls has a 28-point-wide target. The default circles are about 19 points across in Minimal and 23 in the other compact themes. With monochrome controls, hover for colors. Use F6, arrow keys and Return for the window controls. Hover over the expansion button for tiling. Alt-click it for zoom or restore.

Drag **Window button size** below Frame color to resize close, minimize and zoom together. The size ranges from 10 to 24 points in compact themes and 10 to 18 in Standard. The preview and Native windows update as you drag. Other windows framed by Nautica update when you release. Smaller circles keep the same click area. Use the reset arrow to restore the current theme’s original size.

All seven themes have **Frame color**, **Dark to light**, **Acrylic transparency**, **Active window stroke** and **Blur**. Each theme remembers its own choices. A thin white line follows the active window. Click the sample next to the switch to change the stroke color or switch it off. Click the reset arrow to restore white and turn the stroke back on.

The middle of **Dark to light** keeps the selected color. Drag left toward black or right toward white. **Acrylic transparency** controls how much of the blurred wallpaper shows through. At 0% the frame is opaque. **Blur** adjusts the softness of the wallpaper. Standard uses a light tint over its integrated toolbars to keep app controls readable. Reduce transparency and Increase contrast keep frames opaque.

**Frame color** starts at Neutral. In Acrylic, Neutral keeps the wallpaper’s blurred detail in grayscale. Gray keeps the original Acrylic tint. Ocean, Lagoon, Sage, Honey, Rose and Iris follow Light and Dark. The multicolor button opens a picker with RGB, saturation and a six-digit hex field. Apply saves the color. Escape cancels. Resetting a row leaves your other choices intact. **Restore Defaults** resets the current theme.

Under **Title bar actions**, drag to reorder, click to hide or show, or restore the original order for the selected app. Secondary actions move into More as the window narrows. Search opens inside supported title bars. Use **Hide controls when viewing images** to reveal the controls at the top of a photo in Preview or Quick Look. Quick Look sends photo edits to Preview for review before saving.

The Swift renderer samples the desktop behind the frame. Content stays opaque. External windows with server decorations use the theme’s opaque palette and active border color. Applications with their own integrated title bars and attached sheets retain their controls. In a windowed test session the host controls windows outside the session.

## Dock

**Desktop & Dock** controls position, size, magnification, hiding, indicators and window previews. With magnification enabled, the icon under the pointer grows most. Neighboring icons gradually grow and shrink as you move along the Dock. The divider stays the same width. Reduce Motion and Low Power turn magnification off. With previews enabled, hover over a running app with several windows and click a thumbnail or use arrows and Return. Use **Dock theme** in either pane to match the windows or choose a separate look. Drop a PNG onto the image well, then use the texture, choose one of its colors or request an AI suggestion. AI uses sampled colors and the configured model. Review the preview and click Apply. **Icon Studio** edits app and file icons separately.

Drag a Finder folder to the section with Downloads and Trash. Right-click the folder to set its view, display and sorting. Automatic chooses a fan for a small set with room and a grid otherwise. Scroll for more entries. Removing a folder from the Dock leaves the files alone. Date Added starts with filesystem change time for local files and modification time for shared files. The desktop keeps the ordering timestamp while an item stays in the folder during that session.

## Adding a preset

Add the stable ID, display name, two palettes, material values and preferred controls in Kit/Style/TitleBarTheme.swift. Include the ID in the front service allowlist. FrameThemes.swift exports the catalog to window_lights.py for both the Native atlas and server decorations. Run the Kit checks, then tests/check-frames.sh with a private evidence directory. Use supplied screenshots to compare both scales, idle and hover states, truncation, fallback colors and contrast. Screenshots are design references. They cannot install code.
