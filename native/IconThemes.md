# Icon Studio

Open **Icon Studio** from Applications, Spotlight or System Settings → Appearance. Run `pacific-native icons` with this version installed, or `./native/start.py icons` from a built checkout. The sidebar has the icon sets, styles for all apps and your own looks. The Apps grid includes installed launchers from Finder. Search by display name. Changes follow the launcher ID so similarly named apps can have different icons. Folders & Files lists the built-in file and folder icons. The inspector on the right changes the selected icon, or all apps at once.

- **Find an app** by typing its name or pressing ⌘F. The first match is selected. Use the arrow keys to move, Return to finish searching and Escape to clear. The same search works in Folders & Files.
- **Picture** shows a few choices for the selected app, folder or file. Open **Icon Library** with the toolbar button, the dots beside the pictures, or ⌘L. Click any picture to try it in the draft. Finder keeps its original green face until you choose a replacement.
- **Search** by name, color or set. Try `glow`, `diagonal` or `cube silver`. Search for `metal` under **Folders & Files** to see all seven metal-rimmed folders. Use the arrow keys and Return to choose a picture, or Escape to cancel.
- **Extensions** are one icon under **Folders & Files**. Its picture, size, background, tint and shadow apply to all extensions at once: Box with Triangle, Right Triangle, Pointing Right, Square, Circle, or any other picture from the library. With one of the five shapes, each extension keeps its own colour and sign.
- **Favorites** keeps pictures for later. Hover over a picture and click its heart to add or remove it. Favorites are saved independently of Apply and saved looks.
- **Style:** shape, size, background, tint and shadow, with separate values for dark mode if you want them. A style for all apps leaves folders and files alone, and icons with a style of their own keep it. The Compatibility Portal keeps its icon.
- **This Icon, Selected, All** sets what a change of shape, size, background, tint or shadow is for. With **Selected**, click icons to add or remove them. **All** also reaches icons that have a style of their own and keeps the rest of it. On letter tiles, a tint that can't be read on the tile colors the tile.
- **Inner shadow** adds a soft shade along the inside edge of the icon, strongest at the top. Choose **This Icon**, **Selected** or **All**, then scroll down to **Shadow** and choose **Inner**. It follows the background shape or the visible outline of a picture. Choose **None** to turn it off.
- **Looks:** Save Look keeps the set, all choices and all styles under a name, up to 24.
- ⌘Z and ⇧⌘Z undo and redo. The arrow keys move in the grid, Tab switches sections, Delete resets the selected icon and Return applies.

**Preview on Desktop** temporarily changes the live Native session. Space toggles it. Revert or close to discard. **Apply** saves the changes in the appearance plist. Reset All Icons in the Edit menu followed by Apply returns to Dark Pastels. Select Computer Default to follow the installed icon pack. Custom folder tags keep their own colors.

**Set for All Users** changes the computer default for Pacific accounts. It applies only the selected set, not pictures or styles. Personal choices take precedence. An active local administrator must confirm and authenticate through the installed host helper. Other sessions and Hybrid pick up changes at sign-in. Icon Studio never changes application launch targets, authorization graphics, compatibility guests or unrelated desktops.

**Letters** includes Dark Pastels, Light Pastels, Ink, Paper, Color and Graphite. Dark Pastels is the initial app set. Existing personal packs and individual pictures take precedence. Drag a PNG from Finder into the inspector for a single icon, then preview or apply the result. The desktop saves a normalized 192 × 192 image under a generated identifier. The original file can move or be deleted.

Tern and Tern WebKit use the WhiteSur Safari compass on the desktop in place of the original T tile. A custom picture still takes priority. The browser’s own start page and web page icons stay separate.

Apps without assigned artwork use the first letter of their process name, or the displayed name if the process is unknown. The same process keeps its color. When foreground and background are too close, the letter switches to black or white. Ink also adapts to the chosen custom Dock color.

- **Finder** has a **Letter or Symbol** row. Choose a shortcut or click **Custom…** to type or paste one character. Preview it with the current shape and colors, then click **Apply**. Choosing a picture replaces the symbol.
- **Downloads** uses a matching arrow and tray in each letter set. Open **Folders & Files**, select **Downloads** and press ⌘L to choose a specific version. Reset Icon restores the automatic choice. A Dock folder set to show a stack still displays its contents.

## Artwork

Dark and Light Pastels include hand-drawn letters. Custom colors, new initials, and Finder symbols use the desktop typeface. The desktop draws the Downloads arrow at the current size.

The WhiteSur set and the two alternatives come from vinceliuice. Only the selected upstream SVG files from system packages are converted at build time. The package includes their original sources beside this file, named by set and role, and the GPL texts in /usr/share/licenses/pacific-native. The Swift renderer loads local PNG textures with fixed keys.

- [WhiteSur](https://github.com/vinceliuice/WhiteSur-icon-theme) from whitesur-icon-theme, GPL-3.0-only.
- [McMojave Circle](https://github.com/vinceliuice/McMojave-circle) from mcmojave-circle-icon-theme-git, GPL-3.0.
- [Tela Circle](https://github.com/vinceliuice/Tela-circle-icon-theme) from tela-circle-icon-theme-standard, GPL-3.0-or-later.
