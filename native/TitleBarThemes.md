# Title bar themes and the Dock

In **System Settings → Appearance**, choose Standard, Acrylic, Classic, Graphite, Crystal, Solid or Minimal. The preview shows Finder, Quick Look and a dialog together. The selection applies immediately across the desktop. Standard keeps its original layout. Compact themes have separate control and material settings. With monochrome controls, hover for colors. Use F6, arrow keys and Return for the window controls. Hover over the expansion button for tiling. Alt-click it for zoom or restore.

With **Acrylic** selected, choose **Frame color** below the preview. The default is **Neutral**. Switch between Light and Dark to change its brightness. The frame keeps the wallpaper’s blurred detail in grayscale. Gray keeps the original Acrylic tint. Ocean, Lagoon, Sage, Honey, Rose and Iris also follow Light and Dark. The Dock follows the color when set to Match Windows. Reset Frame color to return to Neutral while keeping shade, transparency, blur and controls. Restore Defaults resets all of those adjustments.

The multicolor button next to the frame swatches opens a picker with RGB sliders and a six-digit hex field. Apply sets the color for Native windows and server-drawn frames. Escape cancels. The reset arrow restores the default.

Under **Title bar actions**, drag to reorder, click to hide or show, or restore the original order for the selected app. Secondary actions move into More as the window narrows. Search opens inside supported title bars. Use **Hide controls when viewing images** to reveal the controls at the top of a photo in Preview or Quick Look. Quick Look sends photo edits to Preview for review before saving.

The Swift renderer samples the desktop behind the frame. Content stays opaque. Increasing contrast or reducing transparency uses solid colors. External windows with server decorations follow the selected theme using its opaque palette. Applications with their own integrated title bars and attached sheets retain their controls. In a windowed test session the host controls windows outside the session.

## Dock

**Desktop & Dock** controls position, size, magnification, hiding, indicators and window previews. With previews enabled, hover over a running app with several windows and click a thumbnail or use arrows and Return. Use **Dock theme** in either pane to match the windows or choose a separate look. Drop a PNG onto the image well, then use the texture, choose one of its colors or request an AI suggestion. AI uses sampled colors and the configured model. Review the preview and click Apply. **Icon Studio** edits app and file icons separately.

Drag a Finder folder to the section with Downloads and Trash. Right-click the folder to set its view, display and sorting. Automatic chooses a fan for a small set with room and a grid otherwise. Scroll for more entries. Removing a folder from the Dock leaves the files alone. Date Added starts with filesystem change time for local files and modification time for shared files. The desktop keeps the ordering timestamp while an item stays in the folder during that session.

## Adding a preset

Add the stable ID, display name, two palettes, material values and preferred controls in Kit/Style/TitleBarTheme.swift. Include the ID in the front service allowlist. FrameThemes.swift exports the catalog to window_lights.py for both the Native atlas and server decorations. Run the Kit checks, then tests/check-frames.sh with a private evidence directory. Use supplied screenshots to compare both scales, idle and hover states, truncation, fallback colors and contrast. Screenshots are design references. They cannot install code.
